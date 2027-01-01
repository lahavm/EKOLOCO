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

    public struct ArtistSummary: Identifiable, Hashable {
        public let id: String
        public let name: String
        public let albumCount: Int
        public let artworkURL: String?

        public init(id: String, name: String, albumCount: Int, artworkURL: String?) {
            self.id = id
            self.name = name
            self.albumCount = albumCount
            self.artworkURL = artworkURL
        }
    }

    private func dictArray(_ value: Any?) -> [[String: Any]] {
        if let array = value as? [[String: Any]] { return array }
        if let single = value as? [String: Any] { return [single] }
        return []
    }

    private func parseAlbums(_ albums: [[String: Any]], config: Config) -> [AlbumItem] {
        albums.compactMap { a in
            guard let id = a["id"] as? String,
                  let name = a["name"] as? String else { return nil }
            let artist = (a["artist"] as? String)
                ?? (a["displayArtist"] as? String)
                ?? "Unknown Artist"
            let coverId = (a["coverArt"] as? String) ?? id
            let year = (a["year"] as? NSNumber)?.intValue ?? (a["year"] as? Int)
            return AlbumItem(
                id: "nd:\(id)",
                name: name,
                artist: artist,
                source: .navidrome,
                coverURL: coverArtURL(config: config, coverArtId: coverId),
                coverPath: nil,
                year: year,
                tracks: []
            )
        }
    }

    public func fetchRecentAlbums(config: Config, size: Int = 24) async -> [AlbumItem] {
        guard let sub = await requestJSON(config: config, path: "getAlbumList2", extra: [
            URLQueryItem(name: "type", value: "newest"),
            URLQueryItem(name: "size", value: String(size))
        ]),
              let list = sub["albumList2"] as? [String: Any] else {
            return []
        }
        return parseAlbums(dictArray(list["album"]), config: config)
    }

    /// Loads the complete Navidrome album library by paging through `getAlbumList2`
    /// (alphabetical order, 500 albums per request as recommended by Subsonic).
    public func fetchAllAlbums(config: Config, pageSize: Int = 500, maxAlbums: Int = 20000) async -> [AlbumItem] {
        guard config.isValid else { return [] }
        let size = max(1, min(pageSize, 500))
        var result: [AlbumItem] = []
        var seen = Set<String>()
        var offset = 0

        while result.count < maxAlbums {
            guard let sub = await requestJSON(config: config, path: "getAlbumList2", extra: [
                URLQueryItem(name: "type", value: "alphabeticalByName"),
                URLQueryItem(name: "size", value: String(size)),
                URLQueryItem(name: "offset", value: String(offset))
            ]),
                  let list = sub["albumList2"] as? [String: Any] else {
                break
            }
            let rawAlbums = dictArray(list["album"])
            if rawAlbums.isEmpty { break }

            for album in parseAlbums(rawAlbums, config: config) where seen.insert(album.id).inserted {
                result.append(album)
                if result.count >= maxAlbums { break }
            }
            if rawAlbums.count < size { break }
            offset += size
        }
        return result
    }

    /// Loads every artist from the Navidrome library via `getArtists`.
    public func fetchAllArtists(config: Config) async -> [ArtistSummary] {
        guard let sub = await requestJSON(config: config, path: "getArtists") else { return [] }
        let indexes = dictArray((sub["artists"] as? [String: Any])?["index"])
        var result: [ArtistSummary] = []
        var seen = Set<String>()

        for index in indexes {
            for a in dictArray(index["artist"]) {
                guard let id = a["id"] as? String,
                      let name = (a["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !name.isEmpty else { continue }
                let key = name.lowercased()
                guard seen.insert(key).inserted else { continue }
                let coverId = a["coverArt"] as? String
                let artwork = coverId.flatMap { coverArtURL(config: config, coverArtId: $0, size: 300) }
                    ?? (a["artistImageUrl"] as? String)
                let albumCount = (a["albumCount"] as? NSNumber)?.intValue ?? (a["albumCount"] as? Int) ?? 0
                result.append(ArtistSummary(id: id, name: name, albumCount: albumCount, artworkURL: artwork))
            }
        }
        return result.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    /// Fetches all albums belonging to a Navidrome artist via `getArtist`.
    public func fetchArtistAlbums(config: Config, artistId: String) async -> [AlbumItem] {
        let rawId = artistId.hasPrefix("nd:") ? String(artistId.dropFirst(3)) : artistId
        guard let sub = await requestJSON(config: config, path: "getArtist", extra: [
            URLQueryItem(name: "id", value: rawId)
        ]),
              let artist = sub["artist"] as? [String: Any] else {
            return []
        }
        return parseAlbums(dictArray(artist["album"]), config: config)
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

    /// Fetches songs similar to the given Subsonic track via `getSimilarSongs2`.
    public func fetchSimilarSongs(config: Config, songId: String, count: Int = 25) async -> [Track] {
        guard let sub = await requestJSON(config: config, path: "getSimilarSongs2", extra: [
            URLQueryItem(name: "id", value: songId),
            URLQueryItem(name: "count", value: String(count))
        ]),
              let container = sub["similarSongs2"] as? [String: Any],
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

    /// Loads the complete Navidrome song library by paging through `search3` with an empty query
    /// (500 songs per page). Falls back to `getRandomSongs` if the server returns nothing on page 0.
    public func fetchAllSongs(config: Config, pageSize: Int = 500, maxSongs: Int = 50000) async -> [Track] {
        guard config.isValid else { return [] }
        let size = max(1, min(pageSize, 500))
        var result: [Track] = []
        var seen = Set<String>()
        var offset = 0

        while result.count < maxSongs {
            guard let sub = await requestJSON(config: config, path: "search3", extra: [
                URLQueryItem(name: "query", value: ""),
                URLQueryItem(name: "songCount", value: String(size)),
                URLQueryItem(name: "songOffset", value: String(offset)),
                URLQueryItem(name: "albumCount", value: "0"),
                URLQueryItem(name: "artistCount", value: "0")
            ]),
                  let searchResult = sub["searchResult3"] as? [String: Any] else {
                break
            }
            let rawSongs = dictArray(searchResult["song"])
            if rawSongs.isEmpty { break }

            for track in rawSongs.compactMap({ parseSong($0, config: config) }) where seen.insert(track.id).inserted {
                result.append(track)
                if result.count >= maxSongs { break }
            }
            if rawSongs.count < size { break }
            offset += size
        }

        if result.isEmpty {
            return await fetchRandomSongs(config: config, size: 500)
        }
        return result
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
        let albumArtist = (s["displayAlbumArtist"] as? String)
            ?? (s["displayArtist"] as? String)
            ?? (s["albumArtist"] as? String)
        let album = (s["album"] as? String) ?? ""
        let albumId = (s["albumId"] as? String).map { "nd:\($0)" }
        let duration = (s["duration"] as? NSNumber)?.doubleValue ?? 0
        let coverId = (s["coverArt"] as? String) ?? (s["albumId"] as? String)
        let coverURL = coverId.flatMap { coverArtURL(config: config, coverArtId: $0) }
        let suffix = s["suffix"] as? String

        let createdStr = s["created"] as? String
        let createdDate: Date? = createdStr.flatMap {
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return f.date(from: $0) ?? ISO8601DateFormatter().date(from: $0)
        }

        return Track(
            id: "nd:\(id)",
            title: title,
            artist: artist,
            album: album,
            albumId: albumId,
            albumArtist: albumArtist,
            trackNumber: s["track"] as? Int,
            duration: duration,
            source: .navidrome,
            subsonicId: id,
            coverURL: coverURL,
            bitrate: s["bitRate"] as? Int,
            sampleRate: s["samplingRate"] as? Int,
            codec: suffix,
            isDownloaded: false,
            dateAdded: createdDate
        )
    }
}
