import CryptoKit
import Foundation

/// Navidrome / Subsonic API client following `eko-net` authentication & URL patterns.
/// Uses MD5 salted token auth (`t = md5(password + salt)`, `s = salt`) with Keychain credentials.
public final class SubsonicClient {
    public struct Config {
        public let baseURL: String
        public let username: String
        public let password: String

        public var isValid: Bool {
            !baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            !password.isEmpty
        }
    }

    private let session: URLSession
    private let apiVersion = "1.16.1"
    private let clientName = "EKOLOCO"

    public init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 10
        cfg.timeoutIntervalForResource = 20
        self.session = URLSession(configuration: cfg)
    }

    private func normalizedBase(_ raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.lowercased().hasPrefix("http://") && !trimmed.lowercased().hasPrefix("https://") {
            trimmed = "https://\(trimmed)"
        }
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        return trimmed
    }

    private func authItems(config: Config) -> [URLQueryItem] {
        let salt = UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12).lowercased()
        let digest = Insecure.MD5.hash(data: Data((config.password + salt).utf8))
        let token = digest.map { String(format: "%02x", $0) }.joined()
        return [
            URLQueryItem(name: "u", value: config.username),
            URLQueryItem(name: "t", value: token),
            URLQueryItem(name: "s", value: String(salt)),
            URLQueryItem(name: "v", value: apiVersion),
            URLQueryItem(name: "c", value: clientName),
            URLQueryItem(name: "f", value: "json")
        ]
    }

    private func endpointURL(config: Config, path: String, extra: [URLQueryItem] = []) -> URL? {
        let base = normalizedBase(config.baseURL)
        guard var comp = URLComponents(string: "\(base)/rest/\(path).view") else { return nil }
        comp.queryItems = authItems(config: config) + extra
        return comp.url
    }

    public func streamURL(config: Config, songId: String) -> URL? {
        endpointURL(config: config, path: "stream", extra: [
            URLQueryItem(name: "id", value: songId),
            URLQueryItem(name: "format", value: "raw")
        ])
    }

    /// Builds a Subsonic download/transcode URL respecting the user's selected DownloadQuality.
    public func downloadURL(config: Config, songId: String, quality: DownloadQuality) -> (url: URL, ext: String)? {
        switch quality {
        case .original:
            guard let url = endpointURL(config: config, path: "download", extra: [
                URLQueryItem(name: "id", value: songId)
            ]) else { return nil }
            return (url, "")
        case .high, .medium, .low:
            let bitrate = quality.maxBitRateKbps ?? 320
            guard let url = endpointURL(config: config, path: "stream", extra: [
                URLQueryItem(name: "id", value: songId),
                URLQueryItem(name: "format", value: "mp3"),
                URLQueryItem(name: "maxBitRate", value: String(bitrate))
            ]) else { return nil }
            return (url, "mp3")
        }
    }

    public func coverArtURL(config: Config, coverArtId: String, size: Int = 512) -> String? {
        endpointURL(config: config, path: "getCoverArt", extra: [
            URLQueryItem(name: "id", value: coverArtId),
            URLQueryItem(name: "size", value: String(size))
        ])?.absoluteString
    }

    private func requestJSON(config: Config, path: String, extra: [URLQueryItem] = []) async -> [String: Any]? {
        guard config.isValid, let url = endpointURL(config: config, path: path, extra: extra) else {
            return nil
        }
        guard let (data, resp) = try? await session.data(from: url),
              let http = resp as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sub = root["subsonic-response"] as? [String: Any],
              (sub["status"] as? String) == "ok" else {
            return nil
        }
        return sub
    }

    public func ping(config: Config) async -> Bool {
        await requestJSON(config: config, path: "ping") != nil
    }

    public func scrobble(config: Config, songId: String, submission: Bool) async {
        _ = await requestJSON(config: config, path: "scrobble", extra: [
            URLQueryItem(name: "id", value: songId),
            URLQueryItem(name: "submission", value: submission ? "true" : "false")
        ])
    }

    public func fetchRecentAlbums(config: Config, size: Int = 24) async -> [AlbumItem] {
        guard let sub = await requestJSON(config: config, path: "getAlbumList2", extra: [
            URLQueryItem(name: "type", value: "newest"),
            URLQueryItem(name: "size", value: String(size))
        ]),
              let list = sub["albumList2"] as? [String: Any],
              let albums = list["album"] as? [[String: Any]] else {
            return []
        }

        return albums.compactMap { a in
            guard let id = a["id"] as? String,
                  let name = a["name"] as? String else { return nil }
            let artist = (a["artist"] as? String) ?? "Unknown Artist"
            let coverId = (a["coverArt"] as? String) ?? id
            return AlbumItem(
                id: "nd:\(id)",
                name: name,
                artist: artist,
                source: .navidrome,
                coverURL: coverArtURL(config: config, coverArtId: coverId),
                coverPath: nil,
                year: a["year"] as? Int,
                tracks: []
            )
        }
    }

    public func fetchAlbumTracks(config: Config, albumId: String) async -> [Track] {
        let rawId = albumId.hasPrefix("nd:") ? String(albumId.dropFirst(3)) : albumId
        guard let sub = await requestJSON(config: config, path: "getAlbum", extra: [
            URLQueryItem(name: "id", value: rawId)
        ]),
              let album = sub["album"] as? [String: Any],
              let songs = album["song"] as? [[String: Any]] else {
            return []
        }
        return songs.compactMap { parseSong($0, config: config) }
    }

    public func fetchRandomSongs(config: Config, size: Int = 40) async -> [Track] {
        guard let sub = await requestJSON(config: config, path: "getRandomSongs", extra: [
            URLQueryItem(name: "size", value: String(size))
        ]),
              let container = sub["randomSongs"] as? [String: Any],
              let songs = container["song"] as? [[String: Any]] else {
            return []
        }
        return songs.compactMap { parseSong($0, config: config) }
    }

    public func searchSongs(config: Config, query: String, count: Int = 30) async -> [Track] {
        guard let sub = await requestJSON(config: config, path: "search3", extra: [
            URLQueryItem(name: "query", value: query),
            URLQueryItem(name: "songCount", value: String(count)),
            URLQueryItem(name: "albumCount", value: "10"),
            URLQueryItem(name: "artistCount", value: "10")
        ]),
              let result = sub["searchResult3"] as? [String: Any],
              let songs = result["song"] as? [[String: Any]] else {
            return []
        }
        return songs.compactMap { parseSong($0, config: config) }
    }

    public struct ArtistInfo {
        public let biography: String?
        public let imageURL: String?
        public let similarArtists: [String]
    }

    /// Fetches artist biography, portrait URL, and similar artists via Subsonic `getArtistInfo2`
    /// (matching `ekologic` / `eko-net`).
    public func fetchArtistInfo(config: Config, artistName: String) async -> ArtistInfo? {
        guard config.isValid else { return nil }
        guard let searchSub = await requestJSON(config: config, path: "search3", extra: [
            URLQueryItem(name: "query", value: artistName),
            URLQueryItem(name: "artistCount", value: "5"),
            URLQueryItem(name: "albumCount", value: "0"),
            URLQueryItem(name: "songCount", value: "0")
        ]),
              let result = searchSub["searchResult3"] as? [String: Any],
              let artists = result["artist"] as? [[String: Any]],
              !artists.isEmpty else {
            return nil
        }

        let match = artists.first {
            ($0["name"] as? String)?.caseInsensitiveCompare(artistName) == .orderedSame
        } ?? artists.first

        guard let artistId = match?["id"] as? String else { return nil }
        guard let infoSub = await requestJSON(config: config, path: "getArtistInfo2", extra: [
            URLQueryItem(name: "id", value: artistId),
            URLQueryItem(name: "count", value: "8")
        ]),
              let info = infoSub["artistInfo2"] as? [String: Any] else {
            return nil
        }

        let rawBio = (info["biography"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanBio = rawBio.flatMap { Self.stripHTML($0) }.flatMap { $0.isEmpty ? nil : $0 }
        let imageURL = (info["largeImageUrl"] as? String)
            ?? (info["mediumImageUrl"] as? String)
            ?? (info["smallImageUrl"] as? String)
        let similar = (info["similarArtist"] as? [[String: Any]])?.compactMap { $0["name"] as? String } ?? []

        return ArtistInfo(biography: cleanBio, imageURL: imageURL, similarArtists: similar)
    }

    private static func stripHTML(_ html: String) -> String {
        var text = html.replacingOccurrences(of: "<br\\s*/?>", with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: "&amp;", with: "&")
        text = text.replacingOccurrences(of: "&quot;", with: "\"")
        text = text.replacingOccurrences(of: "&#39;", with: "'")
        text = text.replacingOccurrences(of: "Read more on Last\\.fm\\.?$", with: "", options: [.regularExpression, .caseInsensitive])
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func parseSong(_ s: [String: Any], config: Config) -> Track? {
        guard let id = s["id"] as? String else { return nil }
        let title = (s["title"] as? String) ?? "Untitled"
        let artist = (s["artist"] as? String) ?? "Unknown Artist"
        let album = (s["album"] as? String) ?? ""
        let albumId = (s["albumId"] as? String).map { "nd:\($0)" }
        let duration = (s["duration"] as? NSNumber)?.doubleValue ?? 0
        let coverId = (s["coverArt"] as? String) ?? (s["albumId"] as? String)
        let coverURL = coverId.flatMap { coverArtURL(config: config, coverArtId: $0) }
        let suffix = s["suffix"] as? String

        return Track(
            id: "nd:\(id)",
            title: title,
            artist: artist,
            album: album,
            albumId: albumId,
            trackNumber: s["track"] as? Int,
            duration: duration,
            source: .navidrome,
            subsonicId: id,
            coverURL: coverURL,
            bitrate: s["bitRate"] as? Int,
            sampleRate: s["samplingRate"] as? Int,
            codec: suffix,
            isDownloaded: false
        )
    }
}
