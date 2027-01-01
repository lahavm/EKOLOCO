import Foundation

/// Unified source identifier across Local Files, Navidrome (Subsonic), and YouTube Music.
public enum TrackSource: String, Codable, CaseIterable, Identifiable {
    case local
    case navidrome
    case youtube

    public var id: String { rawValue }

    /// Compact source badge matching EKOLogic's color language.
    public func badgeLabel(isDownloaded: Bool) -> String {
        switch self {
        case .local:
            return isDownloaded ? "YT ↓" : "LOCAL"
        case .navidrome:
            return "ND"
        case .youtube:
            return isDownloaded ? "YT ↓" : "YT"
        }
    }
}

/// Unified track model shared by all views, playlists, queue, and the playback engine.
public struct Track: Identifiable, Codable, Hashable {
    public let id: String
    public var title: String
    public var artist: String
    public var album: String
    public var albumId: String?
    public var albumArtist: String?
    public var trackNumber: Int?
    public var duration: TimeInterval
    public var source: TrackSource

    /// Local file path (for `.local` tracks or downloaded `.youtube` tracks).
    public var filePath: String?
    /// Navidrome/Subsonic track ID (for `.navidrome` tracks).
    public var subsonicId: String?
    /// YouTube video ID (for `.youtube` tracks).
    public var videoId: String?
    /// Remote cover art URL (YouTube thumbnail or Navidrome getCoverArt URL).
    public var coverURL: String?
    /// Optional local cover art path (embedded extracted or sidecar `.jpg`).
    public var coverPath: String?

    /// Stream properties (when known).
    public var bitrate: Int?
    public var sampleRate: Int?
    public var channels: Int?
    public var codec: String?
    public var replayGainTrackDb: Double?
    public var replayGainAlbumDb: Double?
    public var replayGainTrackPeak: Double?
    public var replayGainAlbumPeak: Double?

    /// True if a YouTube track is saved locally in `<Music>/EKOLOCO/YouTube Downloads`.
    public var isDownloaded: Bool
    /// Optional date the track was added to Navidrome or created on disk.
    public var dateAdded: Date?

    public init(
        id: String,
        title: String,
        artist: String,
        album: String = "",
        albumId: String? = nil,
        albumArtist: String? = nil,
        trackNumber: Int? = nil,
        duration: TimeInterval = 0,
        source: TrackSource,
        filePath: String? = nil,
        subsonicId: String? = nil,
        videoId: String? = nil,
        coverURL: String? = nil,
        coverPath: String? = nil,
        bitrate: Int? = nil,
        sampleRate: Int? = nil,
        channels: Int? = nil,
        codec: String? = nil,
        replayGainTrackDb: Double? = nil,
        replayGainAlbumDb: Double? = nil,
        replayGainTrackPeak: Double? = nil,
        replayGainAlbumPeak: Double? = nil,
        isDownloaded: Bool = false,
        dateAdded: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.album = album
        self.albumId = albumId
        self.albumArtist = albumArtist
        self.trackNumber = trackNumber
        self.duration = duration
        self.source = source
        self.filePath = filePath
        self.subsonicId = subsonicId
        self.videoId = videoId
        self.coverURL = coverURL
        self.coverPath = coverPath
        self.bitrate = bitrate
        self.sampleRate = sampleRate
        self.channels = channels
        self.codec = codec
        self.replayGainTrackDb = replayGainTrackDb
        self.replayGainAlbumDb = replayGainAlbumDb
        self.replayGainTrackPeak = replayGainTrackPeak
        self.replayGainAlbumPeak = replayGainAlbumPeak
        self.isDownloaded = isDownloaded
        self.dateAdded = dateAdded
    }

    public var formattedDuration: String {
        guard duration > 0, duration.isFinite else { return "–:––" }
        let total = Int(duration.rounded())
        let m = total / 60
        let s = total % 60
        return String(format: "%d:%02d", m, s)
    }

    public var isLossySource: Bool {
        if source == .youtube { return true }
        guard let c = codec?.lowercased() else { return false }
        return ["mp3", "aac", "m4a", "ogg", "opus"].contains(c)
    }

    public func isLikelyHebrew(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x0590...0x05FF).contains($0.value) }
    }

    public var hasHebrewTitle: Bool { isLikelyHebrew(title) }
    public var hasHebrewArtist: Bool { isLikelyHebrew(artist) }
}

/// Shared helper for splitting combined artist strings on `,` and `&`.
public enum ArtistNames {
    /// Splits a combined artist string on `,` and `&`, trimming whitespace and deduplicating.
    public static func split(_ raw: String) -> [String] {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        var seen = Set<String>()
        var result: [String] = []
        let parts = trimmed.components(separatedBy: CharacterSet(charactersIn: ",&"))
        for part in parts {
            let name = part.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = name.lowercased()
            if !name.isEmpty && seen.insert(key).inserted {
                result.append(name)
            }
        }
        return result
    }

    /// Returns the first individual artist name from a combined string.
    public static func primary(from raw: String) -> String {
        split(raw).first ?? raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Returns true if any individual artist in `raw` matches `target` (case-insensitive).
    public static func contains(_ target: String, in raw: String) -> Bool {
        let needle = target.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return false }
        return split(raw).contains { $0.lowercased() == needle }
    }
}

/// Grouped album representation for cover grids and album detail pages.
public struct AlbumItem: Identifiable, Hashable {
    public let id: String
    public let name: String
    public let artist: String
    public let source: TrackSource
    public let coverURL: String?
    public let coverPath: String?
    public let year: Int?
    public let tracks: [Track]

    public var totalDuration: TimeInterval {
        tracks.reduce(0) { $0 + $1.duration }
    }
}

/// Unified mixed playlist that can contain tracks from Local, Navidrome, and YouTube.
public struct UnifiedPlaylist: Identifiable, Codable, Hashable {
    public let id: String
    public var name: String
    public var description: String
    public var tracks: [Track]
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: String = UUID().uuidString,
        name: String,
        description: String = "",
        tracks: [Track] = [],
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.tracks = tracks
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var coverURL: String? { tracks.compactMap(\.coverURL).first }
    public var coverPath: String? { tracks.compactMap(\.coverPath).first }
}

/// Metadata JSON returned by `eko_scan_music_folder_json` / `eko_read_metadata_json`.
public struct EkoTrackMetadataDTO: Codable {
    public let path: String
    public let title: String?
    public let artist: String?
    public let album: String?
    public let albumArtist: String?
    public let track: UInt32?
    public let duration: Double
    public let bitrate: UInt32?
    public let sampleRate: UInt32?
    public let channels: UInt8?
    public let rgTrackGain: Float?
    public let rgAlbumGain: Float?
    public let rgTrackPeak: Float?
    public let rgAlbumPeak: Float?
}
