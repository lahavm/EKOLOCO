import Foundation

/// YouTube Music metadata & search service modeled on `apolo-cutefish`'s `ytm_dao.dart`.
public final class YTMService {
    private let client: InnertubeClient

    public init(client: InnertubeClient = InnertubeClient()) {
        self.client = client
    }

    public func searchSongs(query: String, language: String = "en") async -> [Track] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        // Params filter for "Songs" on YouTube Music WEB_REMIX
        let body: [String: Any] = [
            "query": trimmed,
            "params": "EgWKAQIIAWoKEAkQBRAKEAMQBA%3D%3D"
        ]
        guard let root = await client.post(endpoint: "search", body: body, profile: InnertubeClient.webRemix, language: language) else {
            return []
        }

        let tracks = Self.parseSearchResults(root)
        if !tracks.isEmpty { return tracks }

        // Fallback without song filter if no filtered results
        guard let fallbackRoot = await client.post(endpoint: "search", body: ["query": trimmed], profile: InnertubeClient.webRemix, language: language) else {
            return []
        }
        return Self.parseSearchResults(fallbackRoot)
    }

    public func fetchSuggestions(seedQuery: String? = nil, language: String = "en") async -> [Track] {
        let q = (seedQuery?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? seedQuery!
            : "top hits 2026"
        return await searchSongs(query: q, language: language)
    }

    /// Builds a radio/station queue starting from a seed track using YouTube Music's `next`
    /// endpoint (`playlistId: "RDAMVM<videoId>"` matching `apolo-cutefish`'s `fetchRadio`).
    /// For local or Navidrome tracks without a `videoId`, resolves the matching YouTube track first.
    public func fetchStationTracks(for track: Track, language: String = "en") async -> [Track] {
        var seedVideoId = track.videoId
        if seedVideoId == nil || seedVideoId?.isEmpty == true {
            let query = "\(track.artist) \(track.title)".trimmingCharacters(in: .whitespacesAndNewlines)
            if let match = await searchSongs(query: query, language: language).first {
                seedVideoId = match.videoId
            }
        }

        if let vid = seedVideoId, !vid.isEmpty {
            let body: [String: Any] = [
                "playlistId": "RDAMVM\(vid)",
                "params": "wAEB8gECeAE%3D",
                "enablePersistentPlaylistPanel": true,
                "isAudioOnly": true,
                "tunerSettingValue": "AUTOMIX_SETTING_NORMAL"
            ]
            if let root = await client.post(
                endpoint: "next",
                body: body,
                profile: InnertubeClient.webRemix,
                language: language
            ) {
                var found: [Track] = []
                var seen = Set<String>([track.id, "yt:\(vid)"])
                Self.collectStationItems(in: root, into: &found, seen: &seen)
                if !found.isEmpty {
                    print("[YTMService] Radio for \(track.title) (\(vid)): \(found.count) tracks")
                    return found
                }
            }
        }

        // Fallback: search by artist
        let hits = await searchSongs(query: track.artist, language: language)
        return hits.filter { $0.id != track.id }
    }

    private static func collectStationItems(in node: Any, into out: inout [Track], seen: inout Set<String>) {
        if let dict = node as? [String: Any] {
            if let wrapper = dict["playlistPanelVideoWrapperRenderer"] as? [String: Any],
               let primary = wrapper["primaryRenderer"] as? [String: Any],
               let item = primary["playlistPanelVideoRenderer"] as? [String: Any],
               let track = parsePanelVideoRenderer(item),
               seen.insert(track.id).inserted {
                out.append(track)
                return
            }
            if let item = dict["playlistPanelVideoRenderer"] as? [String: Any],
               let track = parsePanelVideoRenderer(item),
               seen.insert(track.id).inserted {
                out.append(track)
                return
            }
            for value in dict.values {
                collectStationItems(in: value, into: &out, seen: &seen)
            }
        } else if let arr = node as? [Any] {
            for elem in arr {
                collectStationItems(in: elem, into: &out, seen: &seen)
            }
        }
    }

    private static func parsePanelVideoRenderer(_ item: [String: Any]) -> Track? {
        guard let vid = item["videoId"] as? String, !vid.isEmpty else { return nil }
        let titleRuns = (item["title"] as? [String: Any])?["runs"] as? [[String: Any]] ?? []
        let title = titleRuns.compactMap { $0["text"] as? String }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }

        let bylineRuns = ((item["shortBylineText"] as? [String: Any])?["runs"] as? [[String: Any]])
            ?? ((item["longBylineText"] as? [String: Any])?["runs"] as? [[String: Any]])
            ?? []
        let artist = bylineRuns.first?["text"] as? String ?? "YouTube Music"

        let lengthRuns = (item["lengthText"] as? [String: Any])?["runs"] as? [[String: Any]] ?? []
        let duration = lengthRuns.first?["text"].flatMap { $0 as? String }.flatMap { parseDuration($0) } ?? 0

        let thumbs = (item["thumbnail"] as? [String: Any])?["thumbnails"] as? [[String: Any]] ?? []
        let coverURL = upgradeThumbnailURL(thumbs.last?["url"] as? String)

        return Track(
            id: "yt:\(vid)",
            title: title,
            artist: artist,
            album: "",
            duration: duration,
            source: .youtube,
            videoId: vid,
            coverURL: coverURL,
            codec: "aac",
            isDownloaded: false
        )
    }

    /// Fetches a real artist biography paragraph from YouTube Music via `search` → `browse`
    /// using the existing `InnertubeClient` (`WEB_REMIX`).
    public func fetchArtistBio(artistName: String, language: String = "en") async -> String? {
        let trimmed = artistName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // Params filter for "Artists" on YouTube Music WEB_REMIX
        let searchBody: [String: Any] = [
            "query": trimmed,
            "params": "EgWKAQIgAWoKEAkQBRAKEAMQBA%3D%3D"
        ]
        guard let searchRoot = await client.post(
            endpoint: "search",
            body: searchBody,
            profile: InnertubeClient.webRemix,
            language: language
        ),
              let browseId = Self.findArtistBrowseId(in: searchRoot, targetName: trimmed) else {
            return nil
        }

        guard let browseRoot = await client.post(
            endpoint: "browse",
            body: ["browseId": browseId],
            profile: InnertubeClient.webRemix,
            language: language
        ) else {
            return nil
        }

        return Self.findDescriptionText(in: browseRoot)
    }

    private static func findArtistBrowseId(in node: Any, targetName: String) -> String? {
        if let dict = node as? [String: Any] {
            if let item = dict["musicResponsiveListItemRenderer"] as? [String: Any],
               let nav = item["navigationEndpoint"] as? [String: Any],
               let browse = nav["browseEndpoint"] as? [String: Any],
               let browseId = browse["browseId"] as? String,
               browseId.hasPrefix("UC") {
                return browseId
            }
            for value in dict.values {
                if let found = findArtistBrowseId(in: value, targetName: targetName) {
                    return found
                }
            }
        } else if let arr = node as? [Any] {
            for elem in arr {
                if let found = findArtistBrowseId(in: elem, targetName: targetName) {
                    return found
                }
            }
        }
        return nil
    }

    private static func findDescriptionText(in node: Any) -> String? {
        if let dict = node as? [String: Any] {
            if let desc = (dict["musicImmersiveHeaderRenderer"] as? [String: Any])?["description"] as? [String: Any],
               let runs = desc["runs"] as? [[String: Any]] {
                let text = runs.compactMap { $0["text"] as? String }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty { return text }
            }
            if let shelf = dict["musicDescriptionShelfRenderer"] as? [String: Any],
               let desc = shelf["description"] as? [String: Any],
               let runs = desc["runs"] as? [[String: Any]] {
                let text = runs.compactMap { $0["text"] as? String }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty { return text }
            }
            for value in dict.values {
                if let found = findDescriptionText(in: value) {
                    return found
                }
            }
        } else if let arr = node as? [Any] {
            for elem in arr {
                if let found = findDescriptionText(in: elem) {
                    return found
                }
            }
        }
        return nil
    }

    private static func parseSearchResults(_ root: [String: Any]) -> [Track] {
        var found: [Track] = []
        var seen = Set<String>()
        collectItems(in: root, into: &found, seen: &seen)
        return found
    }

    private static func collectItems(in node: Any, into out: inout [Track], seen: inout Set<String>) {
        if let dict = node as? [String: Any] {
            if let item = dict["musicResponsiveListItemRenderer"] as? [String: Any],
               let track = parseListItem(item),
               seen.insert(track.id).inserted {
                out.append(track)
                return
            }
            for value in dict.values {
                collectItems(in: value, into: &out, seen: &seen)
            }
        } else if let arr = node as? [Any] {
            for elem in arr {
                collectItems(in: elem, into: &out, seen: &seen)
            }
        }
    }

    private static func parseListItem(_ item: [String: Any]) -> Track? {
        let videoId = (item["playlistItemData"] as? [String: Any])?["videoId"] as? String
            ?? ((item["overlay"] as? [String: Any])?["musicItemThumbnailOverlayRenderer"] as? [String: Any])
                .flatMap { ($0["content"] as? [String: Any])?["musicPlayButtonRenderer"] as? [String: Any] }
                .flatMap { ($0["playNavigationEndpoint"] as? [String: Any])?["watchEndpoint"] as? [String: Any] }
                .flatMap { $0["videoId"] as? String }

        guard let vid = videoId, !vid.isEmpty else { return nil }

        let columns = item["flexColumns"] as? [[String: Any]] ?? []
        let title = extractText(fromColumn: columns.first) ?? "Untitled"
        let subtitleRuns = extractRuns(fromColumn: columns.dropFirst().first)

        var artist = "YouTube Music"
        var album = ""
        var duration: TimeInterval = 0

        let parts = subtitleRuns.filter { $0 != " • " && $0 != "•" && !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        for (i, part) in parts.enumerated() {
            if let parsedDur = parseDuration(part) {
                duration = parsedDur
            } else if i == 0 {
                artist = part
            } else if album.isEmpty && !part.lowercased().contains("play") && !part.lowercased().contains("view") && !part.lowercased().contains("song") {
                album = part
            }
        }

        let thumbs = (((item["thumbnail"] as? [String: Any])?["musicThumbnailRenderer"] as? [String: Any])?["thumbnail"] as? [String: Any])?["thumbnails"] as? [[String: Any]] ?? []
        let rawCover = thumbs.last?["url"] as? String
        let coverURL = upgradeThumbnailURL(rawCover)

        return Track(
            id: "yt:\(vid)",
            title: title,
            artist: artist,
            album: album,
            duration: duration,
            source: .youtube,
            videoId: vid,
            coverURL: coverURL,
            codec: "aac",
            isDownloaded: false
        )
    }

    /// Upgrades Googleusercontent thumbnails (often 60×60 or 120×120) to crisp 544×544 Retina art.
    public static func upgradeThumbnailURL(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        if raw.contains("googleusercontent.com"), let eq = raw.lastIndex(of: "=") {
            return String(raw[..<eq]) + "=w544-h544-l90-rj"
        }
        if raw.contains("default.jpg") {
            return raw
                .replacingOccurrences(of: "mqdefault.jpg", with: "hqdefault.jpg")
                .replacingOccurrences(of: "/default.jpg", with: "/hqdefault.jpg")
        }
        return raw
    }

    private static func extractText(fromColumn col: [String: Any]?) -> String? {
        let runs = extractRuns(fromColumn: col)
        let joined = runs.joined().trimmingCharacters(in: .whitespacesAndNewlines)
        return joined.isEmpty ? nil : joined
    }

    private static func extractRuns(fromColumn col: [String: Any]?) -> [String] {
        guard let renderer = col?["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any],
              let textObj = renderer["text"] as? [String: Any],
              let runs = textObj["runs"] as? [[String: Any]] else {
            return []
        }
        return runs.compactMap { $0["text"] as? String }
    }

    private static func parseDuration(_ str: String) -> TimeInterval? {
        let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.contains(":") else { return nil }
        let pieces = trimmed.split(separator: ":").compactMap { Int($0) }
        guard pieces.count >= 2 && pieces.count <= 3 else { return nil }
        if pieces.count == 2 {
            return TimeInterval(pieces[0] * 60 + pieces[1])
        }
        return TimeInterval(pieces[0] * 3600 + pieces[1] * 60 + pieces[2])
    }
}
