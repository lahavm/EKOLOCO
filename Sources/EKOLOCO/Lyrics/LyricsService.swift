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
        var comp = URLComponents(string: "https://lrclib.net/api/get")
        var items: [URLQueryItem] = [
            URLQueryItem(name: "artist_name", value: track.artist),
            URLQueryItem(name: "track_name", value: track.title)
        ]
        if !track.album.isEmpty && track.album != "YouTube Downloads" && track.album != "Local Library" {
            items.append(URLQueryItem(name: "album_name", value: track.album))
        }
        if track.duration > 0 {
            items.append(URLQueryItem(name: "duration", value: String(Int(track.duration.rounded()))))
        }
        comp?.queryItems = items

        guard let url = comp?.url,
              let (data, resp) = try? await session.data(from: url),
              let http = resp as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        if let synced = json["syncedLyrics"] as? String, !synced.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let parsed = Self.parseLRC(synced, totalDurationMs: Int(track.duration * 1000), source: "LRCLIB") {
            return parsed
        }

        if let plain = json["plainLyrics"] as? String, !plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let lines = plain.components(separatedBy: .newlines).map { line in
                LyricLine(
                    startMs: 0,
                    endMs: 0,
                    words: line.split(whereSeparator: { $0.isWhitespace }).map { LyricWord(text: String($0), startMs: 0, endMs: 0) }
                )
            }
            return CachedLyrics(synced: false, byWord: false, source: "LRCLIB", lines: lines)
        }

        return nil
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
