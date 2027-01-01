import Combine
import Foundation
import SwiftUI

/// Central observable state coordinating the EKO audio engine, all three music sources,
/// unified queue, auto-skip, lyrics, real-time bit-perfect diagnostics, and FFT spectrum.
@MainActor
public final class AppState: ObservableObject {
    public let settings = SettingsStore()
    public let playlistStore = PlaylistStore()
    public let engine = AudioEngineBridge()
    public let nowPlaying = NowPlayingManager()
    public let localService = LocalLibraryService()
    public let subsonic = SubsonicClient()
    public let ytm = YTMService()
    public let streamResolver = YTMStreamResolver()
    public let lyricsService = LyricsService()
    public let downloadManager: YouTubeDownloadManager
    public let audioProxy: LocalAudioProxy

    // Navigation & UI
    @Published public var selectedTab: SidebarTab = .home
    @Published public var selectedAlbum: AlbumItem?
    @Published public var selectedArtistName: String? = nil
    @Published public var selectedPlaylistId: String?
    @Published public var showQueuePanel: Bool = false
    @Published public var showLyricsInNowPlaying: Bool = false
    @Published public var showSettingsSheet: Bool = false
    @Published public var inspectedTrack: Track? = nil
    @Published public var searchQuery: String = ""
    @Published public var sourceFilter: TrackSource? = nil

    // Libraries
    @Published public var localTracks: [Track] = []
    @Published public var navidromeAlbums: [AlbumItem] = []
    @Published public var navidromeArtists: [SubsonicClient.ArtistSummary] = []
    @Published public var navidromeTracks: [Track] = []
    @Published public var navidromeOnline: Bool = false
    @Published public var isLoadingNavidrome: Bool = false
    @Published public var isScanningLocal: Bool = false

    // YouTube & Global Search
    @Published public var youtubeSearchQuery: String = ""
    @Published public var youtubeResults: [Track] = []
    @Published public var youtubeSuggestions: [Track] = []
    @Published public var isSearchingYouTube: Bool = false
    @Published public var globalYouTubeMatches: [Track] = []
    @Published public var isGlobalSearching: Bool = false

    // Playback & Queue
    @Published public var queue: [Track] = []
    @Published public var queueIndex: Int = 0
    @Published public var currentTrack: Track?
    @Published public var isPlaying: Bool = false
    @Published public var isPaused: Bool = false
    @Published public var position: Double = 0
    @Published public var duration: Double = 0
    @Published public var buffered: Double = 0
    @Published public var shuffleEnabled: Bool = false
    @Published public var repeatMode: RepeatMode = .off
    @Published public var availableDevices: [String] = []
    @Published public var statusMessage: String?

    // Real-time Bit-Perfect & Visualizer
    @Published public var engineStatus: EkoEngineStatus?
    @Published public var bitPerfectReport: BitPerfectReport = BitPerfectReport(
        isBitPerfect: false,
        isLossySource: false,
        signalPath: .inactive,
        reasons: []
    )
    @Published public var spectrumBands: [Float] = Array(repeating: 0, count: 32)

    // Lyrics
    @Published public var currentLyrics: CachedLyrics?
    @Published public var isLoadingLyrics: Bool = false

    public enum RepeatMode: Int, CaseIterable {
        case off, all, one
    }

    private var pollTimer: Timer?
    private var lyricsTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()
    private var hasStartedAnyPlayback = false
    private var autoSkipStreak = 0
    private var statusSawPlaying = false
    private var pendingResumePosition: Double? = nil
    private var lastSavedPosition: Double = -1
    private var lastSaveTime: Date = .distantPast

    public init() {
        self.downloadManager = YouTubeDownloadManager(
            resolver: streamResolver,
            downloadsDir: settings.downloadsDirectory
        )
        self.audioProxy = LocalAudioProxy(resolver: streamResolver)

        // Restore persistent queue and exact playback position without auto-playing
        if !playlistStore.persistedQueue.isEmpty {
            self.queue = playlistStore.persistedQueue
            self.queueIndex = min(playlistStore.persistedQueueIndex, playlistStore.persistedQueue.count - 1)
            self.currentTrack = queue[queueIndex]
            self.position = playlistStore.persistedPosition
            self.duration = queue[queueIndex].duration
            if playlistStore.persistedPosition > 0.5 {
                self.pendingResumePosition = playlistStore.persistedPosition
            }
        }

        // Apply saved audio settings to eko-core
        engine.setVolume(settings.volume)
        engine.setDevice(settings.outputDevice.isEmpty ? nil : settings.outputDevice)
        engine.setEQ(enabled: settings.eqEnabled, preamp: settings.eqPreamp, gains: settings.eqGains)
        availableDevices = AudioEngineBridge.listOutputDevices()

        setupMediaKeys()
        setupSettingsObservers()
        startPolling()

        Task {
            await refreshAllSources()
        }
    }

    deinit {
        pollTimer?.invalidate()
        lyricsTask?.cancel()
        audioProxy.stop()
    }

    private func setupMediaKeys() {
        nowPlaying.onPlay = { [weak self] in Task { @MainActor in self?.resume() } }
        nowPlaying.onPause = { [weak self] in Task { @MainActor in self?.pause() } }
        nowPlaying.onTogglePlayPause = { [weak self] in Task { @MainActor in self?.togglePlayPause() } }
        nowPlaying.onNext = { [weak self] in Task { @MainActor in self?.nextTrack() } }
        nowPlaying.onPrevious = { [weak self] in Task { @MainActor in self?.previousTrack() } }
        nowPlaying.onSeek = { [weak self] secs in Task { @MainActor in self?.seek(to: secs) } }
    }

    private func setupSettingsObservers() {
        settings.$volume
            .dropFirst()
            .sink { [weak self] v in self?.engine.setVolume(v) }
            .store(in: &cancellables)

        settings.$outputDevice
            .dropFirst()
            .sink { [weak self] dev in
                self?.engine.setDevice(dev.isEmpty ? nil : dev)
            }
            .store(in: &cancellables)

        Publishers.CombineLatest3(settings.$eqEnabled, settings.$eqPreamp, settings.$eqGains)
            .dropFirst()
            .sink { [weak self] enabled, preamp, gains in
                self?.engine.setEQ(enabled: enabled, preamp: preamp, gains: gains)
            }
            .store(in: &cancellables)

        settings.$localFolders
            .dropFirst()
            .sink { [weak self] _ in
                Task { await self?.rescanLocalLibrary() }
            }
            .store(in: &cancellables)

        settings.$enableYouTube
            .dropFirst()
            .sink { [weak self] enabled in
                if !enabled && self?.selectedTab == .youtube {
                    self?.selectedTab = .home
                }
            }
            .store(in: &cancellables)

        // Smart live search: automatically query Navidrome & YouTube as you type (350ms debounce)
        $searchQuery
            .dropFirst()
            .removeDuplicates()
            .debounce(for: .milliseconds(350), scheduler: RunLoop.main)
            .sink { [weak self] q in
                guard let self else { return }
                if q.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    self.globalYouTubeMatches = []
                } else {
                    Task { await self.performGlobalSearch() }
                }
            }
            .store(in: &cancellables)
    }

    private func startPolling() {
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.pollEngine()
            }
        }
    }

    private func pollEngine() {
        let st = engine.status()
        self.engineStatus = st

        if let st {
            self.position = st.positionSeconds
            if st.durationSeconds > 0 {
                self.duration = st.durationSeconds
            } else if let cur = currentTrack {
                self.duration = cur.duration
            }
            self.buffered = st.bufferedSeconds
            let wasPlaying = self.isPlaying
            self.isPlaying = st.playing

            if st.playing {
                self.statusSawPlaying = true
                self.autoSkipStreak = 0
                self.spectrumBands = engine.spectrumBands()
                if let resumeAt = self.pendingResumePosition {
                    self.pendingResumePosition = nil
                    self.engine.seek(seconds: resumeAt)
                    self.position = resumeAt
                }
                if Date().timeIntervalSince(lastSaveTime) >= 2.0 && abs(self.position - lastSavedPosition) >= 0.5 {
                    persistPlaybackPosition()
                }
            } else {
                // Smooth decay when paused/stopped
                self.spectrumBands = self.spectrumBands.map { $0 * 0.85 }
            }

            // Detect end-of-track automatically when the engine stops playing on its own
            if wasPlaying && !st.playing && !isPaused && hasStartedAnyPlayback && statusSawPlaying {
                handleTrackEnded()
            }
        }

        updateBitPerfectReport(status: st)
        if let cur = currentTrack {
            nowPlaying.update(track: cur, isPlaying: isPlaying, elapsed: position, duration: duration)
        }
    }

    private func handleTrackEnded() {
        statusSawPlaying = false
        switch repeatMode {
        case .one:
            if let cur = currentTrack {
                Task { await startTrack(cur) }
            }
        case .all:
            nextTrack()
        case .off:
            if queueIndex + 1 < queue.count || shuffleEnabled {
                nextTrack()
            } else {
                isPlaying = false
            }
        }
    }

    private func updateBitPerfectReport(status: EkoEngineStatus?) {
        let eqActive = settings.eqEnabled && (settings.eqPreamp != 0 || settings.eqGains.contains(where: { $0 != 0 }))
        let rgDb = appliedReplayGainDb(for: currentTrack)
        let info: EkoSealInput.StreamInfo? = status.map {
            EkoSealInput.StreamInfo(
                rate: $0.rate,
                srcRate: $0.srcRate,
                devRate: $0.devRate,
                bits: $0.bits,
                codec: $0.codec,
                device: $0.device
            )
        }

        let input = EkoSealInput(
            engineActive: status != nil,
            info: info,
            eq: EkoSealInput.EqState(
                mode: "graphic",
                enabled: settings.eqEnabled,
                preamp: settings.eqPreamp,
                gains: settings.eqGains.map { Double($0) },
                paramEnabled: false,
                paramPreamp: 0,
                paramBands: []
            ),
            volume: settings.volume,
            replaygainDb: rgDb,
            replaygainMode: settings.replayGainMode.rawValue
        )

        let path = engine.deriveSignalPath(input: input)
        let lossy = currentTrack?.isLossySource ?? false
        let l = settings.l10n
        var reasons: [String] = []
        if lossy { reasons.append(l.lossyWarning) }
        if path.eqActive || eqActive { reasons.append(l.eqWarning) }
        if path.attenuated { reasons.append(l.volumeWarning) }
        if path.rgActive { reasons.append(l.replayGainWarning) }
        if path.resampled { reasons.append(l.resampleWarning) }
        if path.osResampled { reasons.append(l.osResampleWarning) }

        let pure = path.active && path.pure && !lossy
        self.bitPerfectReport = BitPerfectReport(
            isBitPerfect: pure,
            isLossySource: lossy,
            signalPath: path,
            reasons: reasons
        )
    }

    private func appliedReplayGainDb(for track: Track?) -> Double? {
        guard let track else { return nil }
        let raw: Double?
        switch settings.replayGainMode {
        case .off: return nil
        case .track: raw = track.replayGainTrackDb
        case .album: raw = track.replayGainAlbumDb ?? track.replayGainTrackDb
        }
        guard let v = raw, abs(v) > 0.01 else { return nil }
        return v
    }

    // MARK: - Playback Controls

    public func playTrack(_ track: Track, in context: [Track]? = nil) {
        if let context, !context.isEmpty {
            queue = context
            queueIndex = context.firstIndex(where: { $0.id == track.id }) ?? 0
        } else if let existing = queue.firstIndex(where: { $0.id == track.id }) {
            queueIndex = existing
        } else {
            queue.insert(track, at: min(queueIndex + (queue.isEmpty ? 0 : 1), queue.count))
            queueIndex = queue.firstIndex(where: { $0.id == track.id }) ?? 0
        }
        playlistStore.saveQueue(queue, index: queueIndex)
        Task { await startTrack(track) }
    }

    public func playNext(_ track: Track) {
        if queue.isEmpty {
            playTrack(track)
            return
        }
        let insertIdx = min(queueIndex + 1, queue.count)
        queue.insert(track, at: insertIdx)
        playlistStore.saveQueue(queue, index: queueIndex)
    }

    public func addToQueue(_ track: Track) {
        queue.append(track)
        playlistStore.saveQueue(queue, index: queueIndex)
    }

    /// Starts playing the chosen track immediately, then populates the queue with similar songs
    /// from Navidrome (`getSimilarSongs2`), YouTube Music (`RDAMVM` radio), and local library matches.
    public func createStation(from seed: Track) {
        playTrack(seed, in: [seed])
        statusMessage = "Creating station for \(seed.title)..."
        let lang = settings.language.rawValue
        let ytEnabled = settings.enableYouTube
        let ndOnline = navidromeOnline
        let cfg = SubsonicClient.Config(
            baseURL: settings.navidromeURL,
            username: settings.navidromeUser,
            password: settings.navidromePassword()
        )
        let localSnapshot = localTracks

        Task {
            var similar: [Track] = []
            var seen = Set<String>([seed.id])

            if ndOnline, let songId = seed.subsonicId {
                let ndSimilar = await subsonic.fetchSimilarSongs(config: cfg, songId: songId, count: 25)
                for t in ndSimilar where seen.insert(t.id).inserted {
                    similar.append(t)
                }
            }

            if ytEnabled && similar.count < 15 {
                let ytSimilar = await ytm.fetchStationTracks(for: seed, language: lang)
                for t in ytSimilar where seen.insert(t.id).inserted {
                    similar.append(t)
                }
            }

            if similar.count < 10 {
                let localMatches = localSnapshot.filter {
                    $0.id != seed.id && (
                        $0.artist.localizedCaseInsensitiveContains(seed.artist) ||
                        (!seed.album.isEmpty && $0.album.localizedCaseInsensitiveContains(seed.album))
                    )
                }.shuffled()
                for t in localMatches where seen.insert(t.id).inserted {
                    similar.append(t)
                }
            }

            guard currentTrack?.id == seed.id else { return }
            let stationQueue = [seed] + Array(similar.prefix(30))
            queue = stationQueue
            queueIndex = 0
            playlistStore.saveQueue(queue, index: 0)
            statusMessage = similar.isEmpty
                ? "No similar tracks found for \(seed.title)."
                : "Station started: \(seed.title) (\(similar.prefix(30).count) similar songs)"
        }
    }

    public func removeFromQueue(at offsets: IndexSet) {
        queue.remove(atOffsets: offsets)
        if queue.isEmpty {
            stop()
            queueIndex = 0
        } else if queueIndex >= queue.count {
            queueIndex = queue.count - 1
        }
        playlistStore.saveQueue(queue, index: queueIndex)
    }

    public func moveQueueItems(from source: IndexSet, to destination: Int) {
        let currentId = queue.indices.contains(queueIndex) ? queue[queueIndex].id : nil
        queue.move(fromOffsets: source, toOffset: destination)
        if let currentId, let newIndex = queue.firstIndex(where: { $0.id == currentId }) {
            queueIndex = newIndex
        }
        playlistStore.saveQueue(queue, index: queueIndex)
    }

    public func clearQueue() {
        stop()
        queue.removeAll()
        queueIndex = 0
        currentTrack = nil
        playlistStore.saveQueue([], index: 0)
    }

    public func togglePlayPause() {
        if isPlaying {
            pause()
        } else if isPaused {
            resume()
        } else if let cur = currentTrack {
            Task { await startTrack(cur) }
        }
    }

    public func persistPlaybackPosition() {
        lastSavedPosition = position
        lastSaveTime = Date()
        playlistStore.savePlaybackPosition(position)
        playlistStore.saveQueue(queue, index: queueIndex)
    }

    public func pause() {
        isPaused = true
        isPlaying = false
        engine.pause()
        persistPlaybackPosition()
    }

    public func resume() {
        isPaused = false
        engine.resume()
        isPlaying = true
    }

    public func stop() {
        isPaused = false
        isPlaying = false
        hasStartedAnyPlayback = false
        statusSawPlaying = false
        engine.stop()
        nowPlaying.clear()
    }

    public func seek(to seconds: Double) {
        pendingResumePosition = nil
        position = seconds
        engine.seek(seconds: seconds)
    }

    public func shutdown() {
        persistPlaybackPosition()
        pollTimer?.invalidate()
        pollTimer = nil
        lyricsTask?.cancel()
        lyricsTask = nil
        audioProxy.stop()
        cancellables.removeAll()
    }

    public func nextTrack() {
        guard !queue.isEmpty else { return }
        if shuffleEnabled && queue.count > 1 {
            var next = Int.random(in: 0..<queue.count)
            if next == queueIndex { next = (next + 1) % queue.count }
            queueIndex = next
        } else if queueIndex + 1 < queue.count {
            queueIndex += 1
        } else if repeatMode == .all {
            queueIndex = 0
        } else {
            return
        }
        playlistStore.saveQueue(queue, index: queueIndex)
        Task { await startTrack(queue[queueIndex]) }
    }

    public func previousTrack() {
        if position > 3.0 {
            seek(to: 0)
            return
        }
        guard !queue.isEmpty else { return }
        if queueIndex > 0 {
            queueIndex -= 1
        } else if repeatMode == .all {
            queueIndex = queue.count - 1
        }
        playlistStore.saveQueue(queue, index: queueIndex)
        Task { await startTrack(queue[queueIndex]) }
    }

    private func startTrack(_ track: Track) async {
        self.currentTrack = track
        self.position = 0
        self.duration = track.duration
        self.isPaused = false
        self.hasStartedAnyPlayback = true
        self.statusSawPlaying = false
        self.statusMessage = nil

        let rgDb = appliedReplayGainDb(for: track).map { Float($0) }
        engine.setReplayGain(db: rgDb)

        // Check offline downloaded YouTube copy first so it works without internet
        if let localPath = track.filePath, FileManager.default.fileExists(atPath: localPath) {
            engine.playFile(path: localPath)
            finishTrackStart(track)
            return
        }
        if let vid = track.videoId, let downloadedURL = downloadManager.localURL(for: vid),
           FileManager.default.fileExists(atPath: downloadedURL.path) {
            var updated = track
            updated.filePath = downloadedURL.path
            updated.isDownloaded = true
            self.currentTrack = updated
            engine.playFile(path: downloadedURL.path)
            finishTrackStart(updated)
            return
        }
        if let sid = track.subsonicId, let downloadedURL = downloadManager.localNavidromeURL(for: sid),
           FileManager.default.fileExists(atPath: downloadedURL.path) {
            var updated = track
            updated.filePath = downloadedURL.path
            updated.isDownloaded = true
            self.currentTrack = updated
            engine.playFile(path: downloadedURL.path)
            finishTrackStart(updated)
            return
        }

        switch track.source {
        case .local:
            handleUnavailableTrack(track, reason: "Local file missing")

        case .navidrome:
            guard let songId = track.subsonicId else {
                handleUnavailableTrack(track, reason: "Missing Navidrome ID")
                return
            }
            let cfg = SubsonicClient.Config(
                baseURL: settings.navidromeURL,
                username: settings.navidromeUser,
                password: settings.navidromePassword()
            )
            guard let url = subsonic.streamURL(config: cfg, songId: songId) else {
                handleUnavailableTrack(track, reason: "Navidrome not configured")
                return
            }
            engine.playURL(url.absoluteString)
            finishTrackStart(track)
            if settings.enableScrobbling {
                Task { await subsonic.scrobble(config: cfg, songId: songId, submission: false) }
            }

        case .youtube:
            guard settings.enableYouTube, let vid = track.videoId else {
                handleUnavailableTrack(track, reason: "YouTube Music disabled")
                return
            }
            guard let stream = await streamResolver.resolve(videoId: vid) else {
                handleUnavailableTrack(track, reason: "Stream unavailable")
                return
            }
            let targetURL = audioProxy.register(videoId: vid, stream: stream) ?? stream.url.absoluteString
            print("[AppState] Playing YouTube \(vid) via \(targetURL.prefix(48))...")
            engine.playURL(targetURL)
            finishTrackStart(track)
        }
    }

    private func finishTrackStart(_ track: Track) {
        isPlaying = true
        playlistStore.recordPlayed(track)
        loadLyrics(for: track)
        nowPlaying.update(track: track, isPlaying: true, elapsed: 0, duration: track.duration)
    }

    private func handleUnavailableTrack(_ track: Track, reason: String) {
        statusMessage = "\(track.title): \(reason)"
        if settings.autoSkipUnavailable && autoSkipStreak < queue.count && queue.count > 1 {
            autoSkipStreak += 1
            nextTrack()
        } else {
            isPlaying = false
        }
    }

    // MARK: - Data Loading

    public func refreshAllSources() async {
        availableDevices = AudioEngineBridge.listOutputDevices()
        downloadManager.refreshIndex()
        await rescanLocalLibrary()
        await refreshNavidrome()
        if !navidromeOnline && settings.enableYouTube {
            await loadYouTubeSuggestions()
        }
    }

    public func rescanLocalLibrary() async {
        isScanningLocal = true
        let scanned = await localService.scan(
            folders: settings.localFolders,
            downloadsDir: settings.downloadsDirectory
        )
        localTracks = scanned
        isScanningLocal = false
    }

    public func refreshNavidrome() async {
        let cfg = SubsonicClient.Config(
            baseURL: settings.navidromeURL,
            username: settings.navidromeUser,
            password: settings.navidromePassword()
        )
        guard cfg.isValid else {
            navidromeOnline = false
            navidromeAlbums = []
            navidromeArtists = []
            navidromeTracks = []
            return
        }
        isLoadingNavidrome = true
        defer { isLoadingNavidrome = false }

        let ok = await subsonic.ping(config: cfg)
        navidromeOnline = ok
        guard ok else { return }

        async let albums = subsonic.fetchAllAlbums(config: cfg)
        async let artists = subsonic.fetchAllArtists(config: cfg)
        async let songs = subsonic.fetchAllSongs(config: cfg)
        navidromeAlbums = await albums
        navidromeArtists = await artists
        navidromeTracks = await songs
    }

    public func navidromeArtist(named name: String) -> SubsonicClient.ArtistSummary? {
        let key = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty else { return nil }
        return navidromeArtists.first { $0.name.lowercased() == key }
            ?? navidromeArtists.first { $0.name.lowercased().contains(key) || key.contains($0.name.lowercased()) }
    }

    public func loadAlbumTracks(for album: AlbumItem) async -> [Track] {
        if album.source == .navidrome {
            let cfg = SubsonicClient.Config(
                baseURL: settings.navidromeURL,
                username: settings.navidromeUser,
                password: settings.navidromePassword()
            )
            return await subsonic.fetchAlbumTracks(config: cfg, albumId: album.id)
        }
        return album.tracks
    }

    public func searchYouTube(_ query: String) async {
        guard settings.enableYouTube else { return }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        settings.addRecentSearch(trimmed)
        isSearchingYouTube = true
        youtubeResults = await ytm.searchSongs(query: trimmed, language: settings.language.rawValue)
        isSearchingYouTube = false
    }

    public func openArtist(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        selectedAlbum = nil
        selectedArtistName = trimmed
        searchQuery = ""
    }

    public func performGlobalSearch() async {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else {
            globalYouTubeMatches = []
            return
        }
        isGlobalSearching = true
        defer { isGlobalSearching = false }

        if navidromeOnline {
            let cfg = SubsonicClient.Config(
                baseURL: settings.navidromeURL,
                username: settings.navidromeUser,
                password: settings.navidromePassword()
            )
            let ndHits = await subsonic.searchSongs(config: cfg, query: q, count: 25)
            let existing = Set(navidromeTracks.map(\.id))
            let newTracks = ndHits.filter { !existing.contains($0.id) }
            if !newTracks.isEmpty {
                navidromeTracks.append(contentsOf: newTracks)
            }
        }

        if settings.enableYouTube {
            globalYouTubeMatches = await ytm.searchSongs(query: q, language: settings.language.rawValue)
        }
    }

    public func loadYouTubeSuggestions() async {
        guard settings.enableYouTube else { return }
        let seed = settings.recentYouTubeSearches.first ?? playlistStore.recentlyPlayed.first?.artist
        youtubeSuggestions = await ytm.fetchSuggestions(seedQuery: seed, language: settings.language.rawValue)
    }

    public func downloadTrack(_ track: Track) {
        switch track.source {
        case .youtube:
            downloadYouTubeTrack(track)
        case .navidrome:
            downloadNavidromeTrack(track)
        case .local:
            break
        }
    }

    public func downloadYouTubeTrack(_ track: Track) {
        let itags = settings.youtubeDownloadQuality.preferredItags
        Task {
            if let url = await downloadManager.download(track, preferredItags: itags) {
                statusMessage = "\(settings.l10n.saved): \(url.lastPathComponent)"
                await rescanLocalLibrary()
            }
        }
    }

    public func downloadNavidromeTrack(_ track: Track) {
        let cfg = SubsonicClient.Config(
            baseURL: settings.navidromeURL,
            username: settings.navidromeUser,
            password: settings.navidromePassword()
        )
        guard cfg.isValid else { return }
        let quality = settings.navidromeDownloadQuality
        Task {
            if let url = await downloadManager.downloadNavidrome(track, config: cfg, subsonic: subsonic, quality: quality) {
                statusMessage = "\(settings.l10n.saved): \(url.lastPathComponent)"
                await rescanLocalLibrary()
            }
        }
    }

    public func downloadAlbum(_ tracks: [Track]) {
        let targets = tracks.filter {
            ($0.source == .youtube && $0.videoId != nil || $0.source == .navidrome && $0.subsonicId != nil)
            && !downloadManager.isDownloaded($0)
        }
        guard !targets.isEmpty else { return }
        let cfg = SubsonicClient.Config(
            baseURL: settings.navidromeURL,
            username: settings.navidromeUser,
            password: settings.navidromePassword()
        )
        let ndQuality = settings.navidromeDownloadQuality
        let ytItags = settings.youtubeDownloadQuality.preferredItags
        Task {
            var count = 0
            for track in targets {
                if track.source == .youtube {
                    if await downloadManager.download(track, preferredItags: ytItags) != nil { count += 1 }
                } else if track.source == .navidrome && cfg.isValid {
                    if await downloadManager.downloadNavidrome(track, config: cfg, subsonic: subsonic, quality: ndQuality) != nil { count += 1 }
                }
            }
            if count > 0 {
                statusMessage = "\(settings.l10n.saved): \(count) tracks"
                await rescanLocalLibrary()
            }
        }
    }

    public func removeDownload(_ track: Track) {
        downloadManager.removeDownload(track)
        Task { await rescanLocalLibrary() }
    }

    public func loadLyrics(for track: Track, forceOnline: Bool = false) {
        lyricsTask?.cancel()
        isLoadingLyrics = true
        currentLyrics = nil
        lyricsTask = Task { [weak self] in
            guard let self else { return }
            let loaded = await self.lyricsService.loadLyrics(
                for: track,
                allowOnline: forceOnline || self.settings.enableOnlineArtistInfo
            )
            guard !Task.isCancelled, self.currentTrack?.id == track.id else { return }
            self.currentLyrics = loaded
            self.isLoadingLyrics = false
        }
    }

    // MARK: - Unified Computed Views

    public var allTracks: [Track] {
        var seen = Set<String>()
        var combined = (localTracks + navidromeTracks).filter { seen.insert($0.id).inserted }
        if let filter = sourceFilter {
            combined = combined.filter { $0.source == filter }
        }
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if !q.isEmpty {
            combined = combined.filter {
                $0.title.localizedCaseInsensitiveContains(q) ||
                $0.artist.localizedCaseInsensitiveContains(q) ||
                $0.album.localizedCaseInsensitiveContains(q)
            }
        }
        return combined
    }

    public var downloadedTracks: [Track] {
        localTracks.filter(\.isDownloaded)
    }

    public var localAlbums: [AlbumItem] {
        let grouped = Dictionary(grouping: localTracks) { "\($0.album)|\($0.albumArtist ?? $0.artist)" }
        return grouped.compactMap { key, tracks in
            guard let first = tracks.first else { return nil }
            return AlbumItem(
                id: "local-album:\(key)",
                name: first.album,
                artist: first.albumArtist ?? first.artist,
                source: first.source,
                coverURL: first.coverURL,
                coverPath: tracks.compactMap(\.coverPath).first,
                year: nil,
                tracks: tracks
            )
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public var allAlbums: [AlbumItem] {
        let combined = localAlbums + navidromeAlbums
        if let filter = sourceFilter {
            return combined.filter { $0.source == filter }
        }
        return combined
    }
}
