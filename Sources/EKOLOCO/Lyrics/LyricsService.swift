import Foundation

/// Fetches synced/unsynced lyrics with local `.lrc` sidecar check, SHA-1 disk cache,
/// and opt-in online lookup via LRCLIB (`lrclib.net`).
public final class LyricsService {
    private let store: LyricsStore
    private let session: URLSession

    public init(store: LyricsStore = LyricsStore()) {
        self.store = store
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 10
        self.session = URLSession(configuration: cfg)
    }

    public func loadLyrics(for track: Track, allowOnline: Bool) async -> CachedLyrics? {
        // 1. Check disk cache
        if let cached = store.load(artist: track.artist, title: track.title) {
            return cached
        }

        // 2. Check sidecar `.lrc` file next to local/downloaded track
        if let path = track.filePath {
            let lrcURL = URL(fileURLWithPath: path).deletingPathExtension().appendingPathExtension("lrc")
            if let text = try? String(contentsOf: lrcURL, encoding: .utf8),
               let parsed = Self.parseLRC(text, totalDurationMs: Int(track.duration * 1000), source: "Local LRC") {
                store.save(parsed, artist: track.artist, title: track.title)
                return parsed
            }
        }

        // 3. Respect privacy toggle for online lookups
        guard allowOnline else { return nil }

        // 4. Query LRCLIB
        if let fetched = await fetchFromLRCLIB(track: track) {
            store.save(fetched, artist: track.artist, title: track.title)
            return fetched
        }

        return nil
    }

    private func fetchFromLRCLIB(track: Track) async -> CachedLyrics? {
        let primaryArtist = Self.primaryArtist(from: track.artist)

        // 1. Exact lookup via /api/get
        if let exact = await fetchLRCLIBGet(
            artist: track.artist,
            title: track.title,
            album: track.album,
            duration: track.duration
        ) {
            return exact
        }

        // 2. Retry /api/get with primary artist and no album (helps multi-artist / compilation tags)
        if primaryArtist != track.artist || !track.album.isEmpty {
            if let fallback = await fetchLRCLIBGet(
                artist: primaryArtist,
                title: track.title,
                album: nil,
                duration: track.duration
            ) {
                return fallback
            }
        }

        // 3. Fuzzy search via /api/search?q=...
        let query = [track.title, primaryArtist]
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        if !query.isEmpty,
           let searched = await fetchLRCLIBSearch(
               queryItems: [URLQueryItem(name: "q", value: query)],
               targetTitle: track.title,
               targetArtist: primaryArtist,
               targetDuration: track.duration
           ) {
            return searched
        }

        // 4. Structured search via /api/search?track_name=...&artist_name=...
        var structuredItems: [URLQueryItem] = [
            URLQueryItem(name: "track_name", value: track.title)
        ]
        if !primaryArtist.isEmpty {
            structuredItems.append(URLQueryItem(name: "artist_name", value: primaryArtist))
        }
        return await fetchLRCLIBSearch(
            queryItems: structuredItems,
            targetTitle: track.title,
            targetArtist: primaryArtist,
            targetDuration: track.duration
        )
    }

    private func fetchLRCLIBGet(artist: String, title: String, album: String?, duration: Double) async -> CachedLyrics? {
        var comp = URLComponents(string: "https://lrclib.net/api/get")
        var items: [URLQueryItem] = [
            URLQueryItem(name: "artist_name", value: artist),
            URLQueryItem(name: "track_name", value: title)
        ]
        if let album, !album.isEmpty && album != "YouTube Downloads" && album != "Local Library" && album != "Navidrome Downloads" {
            items.append(URLQueryItem(name: "album_name", value: album))
        }
        if duration > 0 {
            items.append(URLQueryItem(name: "duration", value: String(Int(duration.rounded()))))
        }
        comp?.queryItems = items

        guard let url = comp?.url,
              let (data, resp) = try? await session.data(from: url),
              let http = resp as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        return Self.parseLRCLIBItem(json, totalDurationMs: Int(duration * 1000))
    }

    private func fetchLRCLIBSearch(
        queryItems: [URLQueryItem],
        targetTitle: String,
        targetArtist: String,
        targetDuration: Double
    ) async -> CachedLyrics? {
        var comp = URLComponents(string: "https://lrclib.net/api/search")
        comp?.queryItems = queryItems

        guard let url = comp?.url,
              let (data, resp) = try? await session.data(from: url),
              let http = resp as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let results = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              !results.isEmpty else {
            return nil
        }

        let normTitle = targetTitle.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let normArtist = targetArtist.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)

        let ranked = results
            .filter { item in
                let synced = (item["syncedLyrics"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let plain = (item["plainLyrics"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                return !synced.isEmpty || !plain.isEmpty
            }
            .map { item -> (item: [String: Any], score: Int) in
                var score = 0
                let synced = (item["syncedLyrics"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if !synced.isEmpty { score += 50 }

                let itemTitle = (item["trackName"] as? String ?? "").lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
                let itemArtist = (item["artistName"] as? String ?? "").lowercased().trimmingCharacters(in: .whitespacesAndNewlines)

                if itemTitle == normTitle {
                    score += 40
                } else if itemTitle.contains(normTitle) || normTitle.contains(itemTitle) {
                    score += 20
                }

                if !normArtist.isEmpty {
                    if itemArtist == normArtist {
                        score += 30
                    } else if itemArtist.contains(normArtist) || normArtist.contains(itemArtist) {
                        score += 15
                    }
                }

                if targetDuration > 0, let itemDur = item["duration"] as? Double {
                    let diff = abs(itemDur - targetDuration)
                    if diff <= 3 {
                        score += 25
                    } else if diff <= 8 {
                        score += 12
                    } else if diff > 25 {
                        score -= 20
                    }
                }
                return (item, score)
            }
            .sorted { $0.score > $1.score }

        guard let best = ranked.first, best.score >= 30 else { return nil }
        return Self.parseLRCLIBItem(best.item, totalDurationMs: Int(targetDuration * 1000))
    }

    private static func parseLRCLIBItem(_ json: [String: Any], totalDurationMs: Int) -> CachedLyrics? {
        if let synced = json["syncedLyrics"] as? String,
           !synced.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let parsed = parseLRC(synced, totalDurationMs: totalDurationMs, source: "LRCLIB") {
            return parsed
        }

        if let plain = json["plainLyrics"] as? String,
           !plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let lines = plain.components(separatedBy: .newlines).map { line in
                LyricLine(
                    startMs: 0,
                    endMs: 0,
                    words: line.split(whereSeparator: { $0.isWhitespace }).map {
                        LyricWord(text: String($0), startMs: 0, endMs: 0)
                    }
                )
            }
            return CachedLyrics(synced: false, byWord: false, source: "LRCLIB", lines: lines)
        }
        return nil
    }

    private static func primaryArtist(from raw: String) -> String {
        let separators = [",", "&", " feat. ", " ft. ", " featuring ", " x ", " X "]
        var result = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for sep in separators {
            if let range = result.range(of: sep, options: .caseInsensitive) {
                let candidate = String(result[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !candidate.isEmpty {
                    result = candidate
                }
            }
        }
        return result
    }

    public static func parseLRC(_ text: String, totalDurationMs: Int, source: String) -> CachedLyrics? {
        let pattern = #"\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\](.*)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }

        var rawEntries: [(startMs: Int, text: String, agent: String?)] = []

        for line in text.components(separatedBy: .newlines) {
            let ns = line as NSString
            let range = NSRange(location: 0, length: ns.length)
            guard let match = regex.firstMatch(in: line, range: range) else { continue }

            let min = Int(ns.substring(with: match.range(at: 1))) ?? 0
            let sec = Int(ns.substring(with: match.range(at: 2))) ?? 0
            var fracMs = 0
            if match.range(at: 3).location != NSNotFound {
                let frac = ns.substring(with: match.range(at: 3))
                if frac.count == 2 {
                    fracMs = (Int(frac) ?? 0) * 10
                } else if frac.count == 1 {
                    fracMs = (Int(frac) ?? 0) * 100
                } else {
                    fracMs = Int(frac.prefix(3)) ?? 0
                }
            }
            let startMs = min * 60_000 + sec * 1_000 + fracMs
            var content = ns.substring(with: match.range(at: 4)).trimmingCharacters(in: .whitespaces)
            var agent: String? = nil
            if content.hasPrefix("v2:") {
                agent = "v2"
                content = String(content.dropFirst(3)).trimmingCharacters(in: .whitespaces)
            } else if content.hasPrefix("v1:") {
                agent = "v1"
                content = String(content.dropFirst(3)).trimmingCharacters(in: .whitespaces)
            }
            rawEntries.append((startMs, content, agent))
        }

        guard !rawEntries.isEmpty else { return nil }
        rawEntries.sort { $0.startMs < $1.startMs }

        var rawLines: [RawLyricLine] = []
        for i in 0..<rawEntries.count {
            let current = rawEntries[i]
            let nextStart: Int
            if i + 1 < rawEntries.count {
                nextStart = rawEntries[i + 1].startMs
            } else {
                nextStart = max(current.startMs + 4000, totalDurationMs)
            }
            let endMs = max(current.startMs + 600, nextStart)
            rawLines.append(RawLyricLine(text: current.text, startMs: current.startMs, endMs: endMs, agent: current.agent))
        }

        let built = LyricWordBuilder.buildLines(from: rawLines)
        return CachedLyrics(synced: true, byWord: built.byWord, source: source, lines: built.lines)
    }
}
