import CryptoKit
import Foundation

/// Atomic SHA-1 JSON lyrics cache modeled on `apolo-cutefish`'s `lyrics_store.dart`.
/// Stores files under `<Caches>/EKOLOCO/letras/<sha1>.json` using `.part` → rename.
public final class LyricsStore {
    private let cacheDir: URL
    private let maxCachedFiles = 500

    public init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = caches.appendingPathComponent("EKOLOCO/letras", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.cacheDir = dir
        let dirCopy = dir
        let limit = maxCachedFiles
        DispatchQueue.global(qos: .utility).async {
            Self.pruneCache(at: dirCopy, maxFiles: limit)
        }
    }

    private static func pruneCache(at dir: URL, maxFiles: Int) {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return }

        var jsonEntries: [(url: URL, date: Date)] = []
        for url in urls {
            if url.pathExtension == "part" {
                try? fm.removeItem(at: url)
                continue
            }
            guard url.pathExtension == "json" else { continue }
            let mdate = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            jsonEntries.append((url, mdate))
        }

        if jsonEntries.count > maxFiles {
            let sorted = jsonEntries.sorted { $0.date < $1.date }
            let removeCount = jsonEntries.count - maxFiles
            for entry in sorted.prefix(removeCount) {
                try? fm.removeItem(at: entry.url)
            }
        }
    }

    private func fileURL(artist: String, title: String) -> URL {
        let key = "\(artist.lowercased().trimmingCharacters(in: .whitespacesAndNewlines))|\(title.lowercased().trimmingCharacters(in: .whitespacesAndNewlines))"
        let digest = Insecure.SHA1.hash(data: Data(key.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return cacheDir.appendingPathComponent("\(hex).json")
    }

    public func load(artist: String, title: String) -> CachedLyrics? {
        let url = fileURL(artist: artist, title: title)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(CachedLyrics.self, from: data)
    }

    public func save(_ lyrics: CachedLyrics, artist: String, title: String) {
        let target = fileURL(artist: artist, title: title)
        let part = target.appendingPathExtension("part")
        guard let data = try? JSONEncoder().encode(lyrics) else { return }
        do {
            try data.write(to: part, options: .atomic)
            let fm = FileManager.default
            if fm.fileExists(atPath: target.path) {
                try? fm.removeItem(at: target)
            }
            try fm.moveItem(at: part, to: target)
        } catch {
            try? FileManager.default.removeItem(at: part)
        }
    }
}
