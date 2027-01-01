import Foundation

/// Persists unified mixed playlists, recently played history, favorites,
/// the playback queue, and the exact playback position across launches
/// (resuming the exact song and place without auto-playing).
public final class PlaylistStore: ObservableObject {
    @Published public var playlists: [UnifiedPlaylist] = [] { didSet { save() } }
    @Published public var recentlyPlayed: [Track] = [] { didSet { save() } }
    @Published public var youtubeFavorites: [Track] = [] { didSet { save() } }
    @Published public var persistedQueue: [Track] = [] { didSet { save() } }
    @Published public var persistedQueueIndex: Int = 0 { didSet { save() } }
    @Published public var persistedPosition: Double = 0 { didSet { save() } }

    private struct DiskState: Codable {
        var playlists: [UnifiedPlaylist] = []
        var recentlyPlayed: [Track] = []
        var youtubeFavorites: [Track] = []
        var persistedQueue: [Track] = []
        var persistedQueueIndex: Int = 0
        var persistedPosition: Double = 0
    }

    private let fileURL: URL

    private var isBooting = true

    public init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            let dir = appSupport.appendingPathComponent("EKOLOCO", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            self.fileURL = dir.appendingPathComponent("library_state.json")
        }
        if let data = try? Data(contentsOf: self.fileURL),
           let state = try? JSONDecoder().decode(DiskState.self, from: data) {
            self.playlists = state.playlists
            self.recentlyPlayed = state.recentlyPlayed
            self.youtubeFavorites = state.youtubeFavorites
            self.persistedQueue = state.persistedQueue
            self.persistedQueueIndex = state.persistedQueueIndex
            self.persistedPosition = state.persistedPosition
        }
        self.isBooting = false
    }

    @discardableResult
    public func createPlaylist(name: String, description: String = "") -> UnifiedPlaylist {
        let pl = UnifiedPlaylist(name: name.trimmingCharacters(in: .whitespacesAndNewlines), description: description)
        playlists.append(pl)
        return pl
    }

    public func renamePlaylist(id: String, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let idx = playlists.firstIndex(where: { $0.id == id }) else { return }
        playlists[idx].name = trimmed
        playlists[idx].updatedAt = Date()
    }

    public func deletePlaylist(id: String) {
        playlists.removeAll { $0.id == id }
    }

    public func addTrack(_ track: Track, to playlistId: String) {
        guard let idx = playlists.firstIndex(where: { $0.id == playlistId }) else { return }
        if !playlists[idx].tracks.contains(where: { $0.id == track.id }) {
            playlists[idx].tracks.append(track)
            playlists[idx].updatedAt = Date()
        }
    }

    public func removeTrack(at offsets: IndexSet, from playlistId: String) {
        guard let idx = playlists.firstIndex(where: { $0.id == playlistId }) else { return }
        playlists[idx].tracks.remove(atOffsets: offsets)
        playlists[idx].updatedAt = Date()
    }

    public func removeTrack(id trackId: String, from playlistId: String) {
        guard let idx = playlists.firstIndex(where: { $0.id == playlistId }) else { return }
        let before = playlists[idx].tracks.count
        playlists[idx].tracks.removeAll { $0.id == trackId }
        if playlists[idx].tracks.count != before {
            playlists[idx].updatedAt = Date()
        }
    }

    public func moveTracks(from source: IndexSet, to destination: Int, in playlistId: String) {
        guard let idx = playlists.firstIndex(where: { $0.id == playlistId }) else { return }
        playlists[idx].tracks.move(fromOffsets: source, toOffset: destination)
        playlists[idx].updatedAt = Date()
    }

    public func recordPlayed(_ track: Track) {
        recentlyPlayed.removeAll { $0.id == track.id }
        recentlyPlayed.insert(track, at: 0)
        if recentlyPlayed.count > 40 {
            recentlyPlayed = Array(recentlyPlayed.prefix(40))
        }
    }

    public func toggleFavorite(_ track: Track) {
        if youtubeFavorites.contains(where: { $0.id == track.id }) {
            youtubeFavorites.removeAll { $0.id == track.id }
        } else {
            youtubeFavorites.insert(track, at: 0)
        }
    }

    public func isFavorite(_ track: Track) -> Bool {
        youtubeFavorites.contains(where: { $0.id == track.id })
    }

    public func saveQueue(_ tracks: [Track], index: Int) {
        persistedQueue = tracks
        persistedQueueIndex = max(0, min(index, max(0, tracks.count - 1)))
    }

    public func savePlaybackPosition(_ seconds: Double) {
        persistedPosition = max(0, seconds)
    }

    private func save() {
        guard !isBooting else { return }
        let state = DiskState(
            playlists: playlists,
            recentlyPlayed: recentlyPlayed,
            youtubeFavorites: youtubeFavorites,
            persistedQueue: persistedQueue,
            persistedQueueIndex: persistedQueueIndex,
            persistedPosition: persistedPosition
        )
        if let data = try? JSONEncoder().encode(state) {
            try? FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}
