import SwiftUI

public struct ContentView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var playlistStore: PlaylistStore

    @AppStorage("ekoloco.sidebarWidth") private var sidebarWidth: Double = 240
    @State private var dragStartWidth: Double? = nil
    @State private var isHoveringResizeHandle = false
    @State private var cursorPushed = false

    private let minSidebarWidth: Double = 180
    private let maxSidebarWidth: Double = 420
    private let defaultSidebarWidth: Double = 240

    public init() {}

    public var body: some View {
        let trimmedSearch = appState.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)

        HStack(spacing: 0) {
            SidebarView()
                .frame(width: min(max(sidebarWidth, minSidebarWidth), maxSidebarWidth))
                .background(Color(nsColor: .windowBackgroundColor))

            sidebarResizeHandle

            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    Group {
                        if !trimmedSearch.isEmpty && appState.selectedAlbum == nil {
                            GlobalSearchResultsView(query: trimmedSearch)
                        } else {
                            mainContent
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    if appState.showQueuePanel {
                        Divider()
                        QueuePanelView()
                            .frame(width: 280)
                            .transition(.move(edge: .trailing))
                    }
                }

                Divider()
                PlayerBarView()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .environment(\.layoutDirection, settings.language.layoutDirection)
        .sheet(isPresented: $appState.showSettingsSheet) {
            SettingsView()
                .environmentObject(appState)
                .environmentObject(settings)
                .environment(\.layoutDirection, settings.language.layoutDirection)
                .frame(minWidth: 660, minHeight: 540)
        }
        .sheet(item: $appState.inspectedTrack) { track in
            SongInfoView(track: track)
                .environmentObject(settings)
                .environmentObject(appState.downloadManager)
                .environment(\.layoutDirection, settings.language.layoutDirection)
        }
    }

    private var sidebarResizeHandle: some View {
        let isActive = isHoveringResizeHandle || dragStartWidth != nil
        let isRTL = settings.language.layoutDirection == .rightToLeft

        return ZStack {
            Rectangle()
                .fill(isActive ? ThemePalette.accent(for: settings.theme).opacity(0.6) : Color(nsColor: .separatorColor))
                .frame(width: isActive ? 2 : 1)
        }
        .frame(width: 7)
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .onHover { hovering in
            isHoveringResizeHandle = hovering
            if hovering && !cursorPushed {
                cursorPushed = true
                NSCursor.resizeLeftRight.push()
            } else if !hovering && cursorPushed {
                cursorPushed = false
                NSCursor.pop()
            }
        }
        .onDisappear {
            if cursorPushed {
                cursorPushed = false
                NSCursor.pop()
            }
        }
        .gesture(
            DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { value in
                    if dragStartWidth == nil {
                        dragStartWidth = min(max(sidebarWidth, minSidebarWidth), maxSidebarWidth)
                    }
                    let base = dragStartWidth ?? sidebarWidth
                    let delta = isRTL ? -value.translation.width : value.translation.width
                    sidebarWidth = min(max(base + delta, minSidebarWidth), maxSidebarWidth)
                }
                .onEnded { _ in
                    dragStartWidth = nil
                }
        )
        .onTapGesture(count: 2) {
            withAnimation(.easeInOut(duration: 0.18)) {
                sidebarWidth = defaultSidebarWidth
            }
        }
        .help("Drag to resize sidebar (double-click to reset)")
    }

    @ViewBuilder
    private var mainContent: some View {
        if let album = appState.selectedAlbum {
            AlbumDetailView(album: album) {
                appState.selectedAlbum = nil
            }
        } else if let artistName = appState.selectedArtistName {
            ArtistDetailView(artistName: artistName) {
                appState.selectedArtistName = nil
            }
        } else {
            switch appState.selectedTab {
            case .home:
                HomeView()
            case .albums:
                CoverGridView(albums: appState.allAlbums, showSourceFilter: true)
            case .artists:
                ArtistsGridView()
            case .tracks:
                TrackTableView(
                    title: settings.l10n.tracks,
                    tracks: appState.allTracks,
                    showSourceFilter: true
                )
            case .navidrome:
                CoverGridView(albums: appState.navidromeAlbums, showSourceFilter: false)
            case .localFiles:
                TrackTableView(
                    title: settings.l10n.localFiles,
                    tracks: appState.localTracks,
                    showSourceFilter: false,
                    emptyMessage: settings.l10n.noLocalTracks
                )
            case .youtube:
                YouTubeView()
            case .favorites:
                TrackTableView(
                    title: settings.l10n.favorites,
                    tracks: playlistStore.youtubeFavorites,
                    showSourceFilter: false,
                    emptyMessage: "No liked songs yet. Tap the heart on any song to save it here."
                )
            case .playlists:
                PlaylistsView()
            case .nowPlaying, .lyrics:
                NowPlayingView()
            }
        }
    }
}

/// Smart live search results showing Artists, Albums, and Tracks ordered by source
/// priority (**Local Files → Navidrome → YouTube Music**) and relevance score.
private struct GlobalSearchResultsView: View {
    let query: String
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var settings: SettingsStore

    private struct ArtistResult: Identifiable {
        let id: String
        let name: String
        let sampleTrack: Track?
        let coverURL: String?
        let score: Int
    }

    var body: some View {
        let l = settings.l10n
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)

        let localMatches = appState.localTracks
            .filter { matches($0, q: q) }
            .sorted { trackScore($0, q: q) > trackScore($1, q: q) }
        let ndMatches = appState.navidromeTracks
            .filter { matches($0, q: q) }
            .sorted { trackScore($0, q: q) > trackScore($1, q: q) }
        let ytMatches = (settings.enableYouTube ? appState.globalYouTubeMatches : [])
            .sorted { trackScore($0, q: q) > trackScore($1, q: q) }

        let artistMatches = matchedArtists(local: localMatches, nd: ndMatches, yt: ytMatches, q: q)
        let albumMatches = appState.allAlbums
            .filter {
                $0.name.localizedCaseInsensitiveContains(q) ||
                $0.artist.localizedCaseInsensitiveContains(q)
            }
            .sorted { albumScore($0, q: q) > albumScore($1, q: q) }

        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Text("\"\(query)\"")
                    .font(.title2.bold())
                Spacer()
                if appState.isGlobalSearching {
                    ProgressView().controlSize(.small)
                }
                Button {
                    appState.searchQuery = ""
                    appState.globalYouTubeMatches = []
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 14)

            Divider()

            if artistMatches.isEmpty && albumMatches.isEmpty && localMatches.isEmpty && ndMatches.isEmpty && ytMatches.isEmpty && !appState.isGlobalSearching {
                VStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 36, weight: .light))
                        .foregroundColor(.secondary)
                    Text(settings.enableYouTube
                         ? "No matches for \"\(query)\"."
                         : "No local matches. Enable YouTube Music in Settings → Privacy to search YouTube.")
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        // 1. Artists shelf
                        if !artistMatches.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(spacing: 6) {
                                    Image(systemName: "music.mic")
                                        .font(.caption.weight(.semibold))
                                        .foregroundColor(ThemePalette.accent(for: settings.theme))
                                    Text(l.artists)
                                        .font(.headline)
                                    Text("(\(artistMatches.count))")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                .padding(.horizontal, 24)

                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 16) {
                                        ForEach(artistMatches) { artist in
                                            VStack(spacing: 6) {
                                                if let sample = artist.sampleTrack {
                                                    ArtworkView(track: sample, size: 96, cornerRadius: 48)
                                                } else {
                                                    ArtworkView(
                                                        coverURL: artist.coverURL,
                                                        coverPath: nil,
                                                        size: 96,
                                                        cornerRadius: 48
                                                    )
                                                }
                                                Text(artist.name)
                                                    .font(.subheadline.weight(.semibold))
                                                    .lineLimit(1)
                                            }
                                            .frame(width: 104)
                                            .contentShape(Rectangle())
                                            .onTapGesture {
                                                appState.openArtist(artist.name)
                                            }
                                        }
                                    }
                                    .padding(.horizontal, 24)
                                }
                            }
                        }

                        // 2. Albums shelf (Local first, then Navidrome, ranked by relevance)
                        if !albumMatches.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(spacing: 6) {
                                    Image(systemName: "square.stack")
                                        .font(.caption.weight(.semibold))
                                        .foregroundColor(ThemePalette.accent(for: settings.theme))
                                    Text(l.albums)
                                        .font(.headline)
                                    Text("(\(albumMatches.count))")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                .padding(.horizontal, 24)

                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 16) {
                                        ForEach(albumMatches) { album in
                                            VStack(alignment: .leading, spacing: 5) {
                                                ZStack(alignment: .topLeading) {
                                                    ArtworkView(
                                                        coverURL: album.coverURL,
                                                        coverPath: album.coverPath,
                                                        size: 132,
                                                        cornerRadius: 8
                                                    )
                                                    Text(album.source.badgeLabel(isDownloaded: album.tracks.contains(where: \.isDownloaded)))
                                                        .font(.system(size: 9, weight: .bold, design: .rounded))
                                                        .padding(.horizontal, 5)
                                                        .padding(.vertical, 2)
                                                        .foregroundColor(ThemePalette.badgeColor(for: album.source))
                                                        .background(ThemePalette.badgeColor(for: album.source).opacity(0.16))
                                                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                                        .padding(6)
                                                }
                                                Text(album.name)
                                                    .font(.subheadline.weight(.semibold))
                                                    .lineLimit(1)
                                                Text(album.artist)
                                                    .font(.caption)
                                                    .foregroundColor(.secondary)
                                                    .lineLimit(1)
                                            }
                                            .frame(width: 132)
                                            .contentShape(Rectangle())
                                            .onTapGesture {
                                                appState.selectedAlbum = album
                                            }
                                        }
                                    }
                                    .padding(.horizontal, 24)
                                }
                            }
                        }

                        // 3. Tracks: Local Files first -> Navidrome -> YouTube Music
                        if !localMatches.isEmpty {
                            resultSection(title: l.localFiles, color: ThemePalette.localGreen, tracks: localMatches)
                        }
                        if !ndMatches.isEmpty {
                            resultSection(title: l.navidrome, color: ThemePalette.ndBlue, tracks: ndMatches)
                        }
                        if !ytMatches.isEmpty {
                            resultSection(title: l.youtube, color: ThemePalette.ytRed, tracks: ytMatches)
                        } else if settings.enableYouTube && appState.isGlobalSearching {
                            HStack(spacing: 8) {
                                ProgressView().controlSize(.small)
                                Text("Searching YouTube Music...")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            .padding(.horizontal, 24)
                        }
                    }
                    .padding(.vertical, 16)
                }
            }
        }
    }

    private func resultSection(title: String, color: Color, tracks: [Track]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Circle().fill(color).frame(width: 7, height: 7)
                Text(title)
                    .font(.headline)
                Text("(\(tracks.count))")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 24)

            LazyVStack(spacing: 0) {
                ForEach(tracks) { track in
                    TrackRowView(track: track, context: tracks)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 4)
                    Divider().padding(.leading, 68)
                }
            }
        }
    }

    private func matchedArtists(local: [Track], nd: [Track], yt: [Track], q: String) -> [ArtistResult] {
        let pool = local + nd + yt
        var seen = Set<String>()
        var out: [ArtistResult] = []
        for track in pool {
            let name = track.artist.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, name.localizedCaseInsensitiveContains(q) else { continue }
            let key = name.lowercased()
            guard seen.insert(key).inserted else { continue }
            let score = textScore(name, q: q) + sourceBonus(track.source)
            out.append(ArtistResult(
                id: key,
                name: name,
                sampleTrack: track,
                coverURL: track.coverURL,
                score: score
            ))
        }
        for artist in appState.navidromeArtists {
            let name = artist.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, name.localizedCaseInsensitiveContains(q) else { continue }
            let key = name.lowercased()
            guard seen.insert(key).inserted else { continue }
            let score = textScore(name, q: q) + sourceBonus(.navidrome)
            out.append(ArtistResult(
                id: key,
                name: name,
                sampleTrack: nil,
                coverURL: artist.artworkURL,
                score: score
            ))
        }
        return out.sorted { $0.score > $1.score }
    }

    private func matches(_ track: Track, q: String) -> Bool {
        track.title.localizedCaseInsensitiveContains(q) ||
        track.artist.localizedCaseInsensitiveContains(q) ||
        track.album.localizedCaseInsensitiveContains(q)
    }

    private func textScore(_ text: String, q: String) -> Int {
        let t = text.lowercased()
        let ql = q.lowercased()
        if t == ql { return 100 }
        if t.hasPrefix(ql) { return 80 }
        if t.contains(" \(ql)") { return 65 }
        if t.contains(ql) { return 45 }
        return 0
    }

    private func sourceBonus(_ source: TrackSource) -> Int {
        switch source {
        case .local: return 3
        case .navidrome: return 2
        case .youtube: return 1
        }
    }

    private func trackScore(_ track: Track, q: String) -> Int {
        let titleS = textScore(track.title, q: q)
        let artistS = textScore(track.artist, q: q) > 0 ? 30 + (textScore(track.artist, q: q) / 5) : 0
        let albumS = textScore(track.album, q: q) > 0 ? 20 : 0
        return max(titleS, artistS, albumS) + sourceBonus(track.source)
    }

    private func albumScore(_ album: AlbumItem, q: String) -> Int {
        let nameS = textScore(album.name, q: q)
        let artistS = textScore(album.artist, q: q) > 0 ? 30 + (textScore(album.artist, q: q) / 5) : 0
        return max(nameS, artistS) + sourceBonus(album.source)
    }
}
