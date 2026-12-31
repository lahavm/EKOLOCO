import AppKit
import Foundation
import MediaPlayer

/// Integrates with macOS Now Playing (Control Center / Lock Screen / Touch Bar / Media Keys)
/// and displays full album artwork instead of the app icon.
public final class NowPlayingManager {
    private var artworkTask: Task<Void, Never>?
    private var currentTrackId: String?
    private var lastIsPlaying: Bool?
    private var lastElapsedWholeSec: Int = -1
    private var lastDurationWholeSec: Int = -1
    private var commandTargets: [(MPRemoteCommand, Any)] = []

    public var onPlay: (() -> Void)?
    public var onPause: (() -> Void)?
    public var onTogglePlayPause: (() -> Void)?
    public var onNext: (() -> Void)?
    public var onPrevious: (() -> Void)?
    public var onSeek: ((Double) -> Void)?

    public init() {
        registerRemoteCommands()
    }

    deinit {
        artworkTask?.cancel()
        for (cmd, token) in commandTargets {
            cmd.removeTarget(token)
        }
    }

    private func registerRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()

        center.playCommand.isEnabled = true
        commandTargets.append((center.playCommand, center.playCommand.addTarget { [weak self] _ in
            self?.onPlay?()
            return .success
        }))

        center.pauseCommand.isEnabled = true
        commandTargets.append((center.pauseCommand, center.pauseCommand.addTarget { [weak self] _ in
            self?.onPause?()
            return .success
        }))

        center.togglePlayPauseCommand.isEnabled = true
        commandTargets.append((center.togglePlayPauseCommand, center.togglePlayPauseCommand.addTarget { [weak self] _ in
            self?.onTogglePlayPause?()
            return .success
        }))

        center.nextTrackCommand.isEnabled = true
        commandTargets.append((center.nextTrackCommand, center.nextTrackCommand.addTarget { [weak self] _ in
            self?.onNext?()
            return .success
        }))

        center.previousTrackCommand.isEnabled = true
        commandTargets.append((center.previousTrackCommand, center.previousTrackCommand.addTarget { [weak self] _ in
            self?.onPrevious?()
            return .success
        }))

        center.changePlaybackPositionCommand.isEnabled = true
        commandTargets.append((center.changePlaybackPositionCommand, center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let ev = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            self?.onSeek?(ev.positionTime)
            return .success
        }))
    }

    public func update(track: Track?, isPlaying: Bool, elapsed: Double, duration: Double) {
        let center = MPNowPlayingInfoCenter.default()
        guard let track = track else {
            if currentTrackId != nil {
                center.nowPlayingInfo = nil
                center.playbackState = .stopped
                currentTrackId = nil
                lastIsPlaying = nil
                lastElapsedWholeSec = -1
                lastDurationWholeSec = -1
            }
            return
        }

        let effectiveDuration = duration > 0 ? duration : track.duration
        let wholeElapsed = Int(max(0, elapsed))
        let wholeDuration = Int(max(0, effectiveDuration))
        let trackChanged = currentTrackId != track.id

        // Skip redundant IPC writes when nothing meaningful changed
        if !trackChanged && lastIsPlaying == isPlaying && lastElapsedWholeSec == wholeElapsed && lastDurationWholeSec == wholeDuration {
            return
        }
        lastIsPlaying = isPlaying
        lastElapsedWholeSec = wholeElapsed
        lastDurationWholeSec = wholeDuration

        var info = center.nowPlayingInfo ?? [:]
        info[MPMediaItemPropertyTitle] = track.title
        info[MPMediaItemPropertyArtist] = track.artist
        info[MPMediaItemPropertyAlbumTitle] = track.album
        info[MPMediaItemPropertyPlaybackDuration] = effectiveDuration
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = max(0, elapsed)
        info[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? 1.0 : 0.0
        center.nowPlayingInfo = info
        center.playbackState = isPlaying ? .playing : .paused

        if trackChanged {
            currentTrackId = track.id
            loadArtwork(for: track)
        }
    }

    public func clear() {
        artworkTask?.cancel()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        MPNowPlayingInfoCenter.default().playbackState = .stopped
        currentTrackId = nil
        lastIsPlaying = nil
        lastElapsedWholeSec = -1
        lastDurationWholeSec = -1
    }

    private func loadArtwork(for track: Track) {
        artworkTask?.cancel()
        artworkTask = Task { [weak self] in
            let image = await Self.resolveImage(for: track)
            guard !Task.isCancelled, self?.currentTrackId == track.id, let image else { return }
            let artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
            await MainActor.run {
                var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
                info[MPMediaItemPropertyArtwork] = artwork
                MPNowPlayingInfoCenter.default().nowPlayingInfo = info
            }
        }
    }

    private static func resolveImage(for track: Track) async -> NSImage? {
        // 1. Local sidecar / extracted cover path
        if let path = track.coverPath, FileManager.default.fileExists(atPath: path),
           let img = NSImage(contentsOfFile: path) {
            return img
        }
        // 2. Embedded or folder sidecar via Rust eko-ffi
        if let filePath = track.filePath,
           let uri = AudioEngineBridge.readCoverDataURI(path: filePath),
           let comma = uri.firstIndex(of: ","),
           let data = Data(base64Encoded: String(uri[uri.index(after: comma)...])),
           let img = NSImage(data: data) {
            return img
        }
        // 3. Remote URL (Navidrome / YouTube thumbnail)
        if let urlStr = track.coverURL, let url = URL(string: urlStr) {
            if let (data, _) = try? await URLSession.shared.data(from: url),
               let img = NSImage(data: data) {
                return img
            }
        }
        return nil
    }
}
