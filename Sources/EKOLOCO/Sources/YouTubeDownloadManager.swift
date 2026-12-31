import Foundation

/// Downloads YouTube & Navidrome audio tracks to `<Music>/EKOLOCO/YouTube Downloads`
/// (and `Navidrome Downloads`) with sidecar `.jpg` cover art and metadata tags via `eko-ffi`.
public final class YouTubeDownloadManager: ObservableObject {
    @Published public private(set) var activeDownloads: Set<String> = []
    @Published public private(set) var downloadedByVideoId: [String: URL] = [:]
    @Published public private(set) var downloadedBySubsonicId: [String: URL] = [:]

    private let resolver: YTMStreamResolver
    private let downloadsDir: URL
    private let navidromeDir: URL

    public init(resolver: YTMStreamResolver, downloadsDir: URL) {
        self.resolver = resolver
        self.downloadsDir = downloadsDir
        self.navidromeDir = downloadsDir.deletingLastPathComponent()
            .appendingPathComponent("Navidrome Downloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: navidromeDir, withIntermediateDirectories: true)
        refreshIndex()
    }

    public func refreshIndex() {
        let fm = FileManager.default
        var ytMap: [String: URL] = [:]
        if let entries = try? fm.contentsOfDirectory(at: downloadsDir, includingPropertiesForKeys: nil) {
            for url in entries where url.pathExtension.lowercased() == "m4a" {
                let stem = url.deletingPathExtension().lastPathComponent
                if let open = stem.lastIndex(of: "["), let close = stem.lastIndex(of: "]"), open < close {
                    let vid = String(stem[stem.index(after: open)..<close])
                    ytMap[vid] = url
                }
            }
        }

        var ndMap: [String: URL] = [:]
        let audioExts: Set<String> = ["flac", "alac", "mp3", "m4a", "ogg", "opus", "wav", "aac"]
        if let entries = try? fm.contentsOfDirectory(at: navidromeDir, includingPropertiesForKeys: nil) {
            for url in entries where audioExts.contains(url.pathExtension.lowercased()) {
                let stem = url.deletingPathExtension().lastPathComponent
                if let open = stem.lastIndex(of: "["), let close = stem.lastIndex(of: "]"), open < close {
                    let tag = String(stem[stem.index(after: open)..<close])
                    if tag.hasPrefix("nd-") {
                        ndMap[String(tag.dropFirst(3))] = url
                    }
                }
            }
        }

        DispatchQueue.main.async {
            self.downloadedByVideoId = ytMap
            self.downloadedBySubsonicId = ndMap
        }
    }

    public func localURL(for videoId: String) -> URL? {
        downloadedByVideoId[videoId]
    }

    public func localNavidromeURL(for subsonicId: String) -> URL? {
        downloadedBySubsonicId[subsonicId]
    }

    public func isDownloaded(_ track: Track) -> Bool {
        if track.isDownloaded { return true }
        if let vid = track.videoId, downloadedByVideoId[vid] != nil { return true }
        if let sid = track.subsonicId, downloadedBySubsonicId[sid] != nil { return true }
        return false
    }

    public func isDownloading(_ track: Track) -> Bool {
        if let vid = track.videoId, activeDownloads.contains(vid) { return true }
        if let sid = track.subsonicId, activeDownloads.contains("nd:\(sid)") { return true }
        return false
    }

    @discardableResult
    public func download(_ track: Track, preferredItags: [Int] = [141, 140, 139]) async -> URL? {
        guard let videoId = track.videoId else { return nil }
        await MainActor.run { activeDownloads.insert(videoId) }
        defer {
            Task { @MainActor in
                self.activeDownloads.remove(videoId)
            }
        }

        guard let stream = await resolver.resolve(videoId: videoId, forceRefresh: false, preferredItags: preferredItags) else {
            return nil
        }

        var req = URLRequest(url: stream.url)
        req.setValue(stream.userAgent, forHTTPHeaderField: "User-Agent")

        guard let (tempURL, resp) = try? await URLSession.shared.download(for: req),
              let http = resp as? HTTPURLResponse,
              (200...299).contains(http.statusCode) else {
            return nil
        }

        let safeArtist = Self.sanitize(track.artist)
        let safeTitle = Self.sanitize(track.title)
        let baseName = "\(safeArtist) - \(safeTitle) [\(videoId)]"
        let destAudio = downloadsDir.appendingPathComponent("\(baseName).m4a")
        let destCover = downloadsDir.appendingPathComponent("\(baseName).jpg")

        let fm = FileManager.default
        defer { try? fm.removeItem(at: tempURL) }
        try? fm.createDirectory(at: downloadsDir, withIntermediateDirectories: true)
        try? fm.removeItem(at: destAudio)
        do {
            try fm.moveItem(at: tempURL, to: destAudio)
        } catch {
            return nil
        }

        _ = AudioEngineBridge.writeTags(
            path: destAudio.path,
            title: track.title,
            artist: track.artist,
            album: track.album.isEmpty ? "YouTube Downloads" : track.album
        )

        if let coverURLStr = track.coverURL, let coverURL = URL(string: coverURLStr),
           let (imgData, _) = try? await URLSession.shared.data(from: coverURL) {
            try? imgData.write(to: destCover, options: .atomic)
        }

        await MainActor.run {
            self.downloadedByVideoId[videoId] = destAudio
        }
        return destAudio
    }

    @discardableResult
    public func downloadNavidrome(
        _ track: Track,
        config: SubsonicClient.Config,
        subsonic: SubsonicClient,
        quality: DownloadQuality
    ) async -> URL? {
        guard let songId = track.subsonicId,
              let dl = subsonic.downloadURL(config: config, songId: songId, quality: quality) else {
            return nil
        }
        let key = "nd:\(songId)"
        await MainActor.run { activeDownloads.insert(key) }
        defer {
            Task { @MainActor in
                self.activeDownloads.remove(key)
            }
        }

        guard let (tempURL, resp) = try? await URLSession.shared.download(from: dl.url),
              let http = resp as? HTTPURLResponse,
              (200...299).contains(http.statusCode) else {
            return nil
        }

        let ext = dl.ext.isEmpty
            ? ((track.codec?.isEmpty == false ? track.codec!.lowercased() : nil) ?? "flac")
            : dl.ext
        let safeArtist = Self.sanitize(track.artist)
        let safeTitle = Self.sanitize(track.title)
        let baseName = "\(safeArtist) - \(safeTitle) [nd-\(songId)]"
        let destAudio = navidromeDir.appendingPathComponent("\(baseName).\(ext)")
        let destCover = navidromeDir.appendingPathComponent("\(baseName).jpg")

        let fm = FileManager.default
        defer { try? fm.removeItem(at: tempURL) }
        try? fm.createDirectory(at: navidromeDir, withIntermediateDirectories: true)
        try? fm.removeItem(at: destAudio)
        do {
            try fm.moveItem(at: tempURL, to: destAudio)
        } catch {
            return nil
        }

        if let coverURLStr = track.coverURL, let coverURL = URL(string: coverURLStr),
           let (imgData, _) = try? await URLSession.shared.data(from: coverURL) {
            try? imgData.write(to: destCover, options: .atomic)
        }

        await MainActor.run {
            self.downloadedBySubsonicId[songId] = destAudio
        }
        return destAudio
    }

    public func removeDownload(_ track: Track) {
        let fm = FileManager.default
        if let videoId = track.videoId, let url = downloadedByVideoId[videoId] {
            let cover = url.deletingPathExtension().appendingPathExtension("jpg")
            try? fm.removeItem(at: url)
            try? fm.removeItem(at: cover)
            downloadedByVideoId.removeValue(forKey: videoId)
        } else if let songId = track.subsonicId, let url = downloadedBySubsonicId[songId] {
            let cover = url.deletingPathExtension().appendingPathExtension("jpg")
            try? fm.removeItem(at: url)
            try? fm.removeItem(at: cover)
            downloadedBySubsonicId.removeValue(forKey: songId)
        }
    }

    private static func sanitize(_ s: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/\\:?%*|\"<>")
        let cleaned = s.components(separatedBy: forbidden).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "Unknown" : String(cleaned.prefix(64))
    }
}
