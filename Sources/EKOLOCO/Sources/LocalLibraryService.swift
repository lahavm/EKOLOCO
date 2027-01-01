import Foundation

/// Scans configured local music folders, `<Music>/EKOLOCO/YouTube Downloads`,
/// and `<Music>/EKOLOCO/Navidrome Downloads` using `eko-core::metadata::scan_music_folder` via `eko-ffi`.
public final class LocalLibraryService {
    public init() {}

    public func scan(folders: [String], downloadsDir: URL) async -> [Track] {
        await Task.detached(priority: .userInitiated) {
            var allPaths = Set<String>()
            var result: [Track] = []
            let fm = FileManager.default

            let ytDlPath = downloadsDir.standardizedFileURL.path
            let ndDlURL = downloadsDir.deletingLastPathComponent()
                .appendingPathComponent("Navidrome Downloads", isDirectory: true)
            let ndDlPath = ndDlURL.standardizedFileURL.path

            var roots = folders
            if !roots.contains(ndDlPath) {
                roots.insert(ndDlPath, at: 0)
            }
            if !roots.contains(ytDlPath) {
                roots.insert(ytDlPath, at: 0)
            }

            for folder in roots {
                let dtos = AudioEngineBridge.scanMusicFolder(path: folder)
                for dto in dtos {
                    guard allPaths.insert(dto.path).inserted else { continue }
                    let isFromYtDownloads = dto.path.hasPrefix(ytDlPath)
                    let isFromNdDownloads = dto.path.hasPrefix(ndDlPath)
                    let isDownloaded = isFromYtDownloads || isFromNdDownloads
                    let fileURL = URL(fileURLWithPath: dto.path)
                    let ext = fileURL.pathExtension.lowercased()
                    let stem = fileURL.deletingPathExtension().lastPathComponent
                    let sidecar = Self.findSidecarCover(nextTo: fileURL)

                    let fileDate: Date? = (try? fm.attributesOfItem(atPath: dto.path)).flatMap { attrs in
                        (attrs[.creationDate] as? Date) ?? (attrs[.modificationDate] as? Date)
                    }

                    let defaultAlbum = isFromYtDownloads
                        ? "YouTube Downloads"
                        : (isFromNdDownloads ? "Navidrome Downloads" : "Local Library")
                    let source: TrackSource = isFromYtDownloads
                        ? .youtube
                        : (isFromNdDownloads ? .navidrome : .local)

                    // Extract embedded bracket tag so downloaded tracks match their online IDs
                    var videoId: String? = nil
                    var subsonicId: String? = nil
                    if let open = stem.lastIndex(of: "["), let close = stem.lastIndex(of: "]"), open < close {
                        let tag = String(stem[stem.index(after: open)..<close])
                        if isFromNdDownloads && tag.hasPrefix("nd-") {
                            subsonicId = String(tag.dropFirst(3))
                        } else if isFromYtDownloads {
                            videoId = tag
                        }
                    }

                    let track = Track(
                        id: "local:\(dto.path)",
                        title: dto.title?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? stem,
                        artist: dto.artist?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? "Unknown Artist",
                        album: dto.album?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? defaultAlbum,
                        albumArtist: dto.albumArtist,
                        trackNumber: dto.track.map { Int($0) },
                        duration: dto.duration,
                        source: source,
                        filePath: dto.path,
                        subsonicId: subsonicId,
                        videoId: videoId,
                        coverPath: sidecar,
                        bitrate: dto.bitrate.map { Int($0) },
                        sampleRate: dto.sampleRate.map { Int($0) },
                        channels: dto.channels.map { Int($0) },
                        codec: ext.isEmpty ? nil : ext,
                        replayGainTrackDb: dto.rgTrackGain.map { Double($0) },
                        replayGainAlbumDb: dto.rgAlbumGain.map { Double($0) },
                        replayGainTrackPeak: dto.rgTrackPeak.map { Double($0) },
                        replayGainAlbumPeak: dto.rgAlbumPeak.map { Double($0) },
                        isDownloaded: isDownloaded,
                        dateAdded: fileDate
                    )
                    result.append(track)
                }
            }

            return result.sorted {
                if $0.album != $1.album { return $0.album.localizedCaseInsensitiveCompare($1.album) == .orderedAscending }
                let t0 = $0.trackNumber ?? 999
                let t1 = $1.trackNumber ?? 999
                if t0 != t1 { return t0 < t1 }
                return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
            }
        }.value
    }

    public static func findSidecarCover(nextTo audioFile: URL) -> String? {
        let dir = audioFile.deletingLastPathComponent()
        let stem = audioFile.deletingPathExtension().lastPathComponent
        let fm = FileManager.default
        for ext in ["jpg", "jpeg", "png", "webp"] {
            let perTrack = dir.appendingPathComponent("\(stem).\(ext)")
            if fm.fileExists(atPath: perTrack.path) {
                return perTrack.path
            }
        }
        for name in ["cover", "folder", "front", "album", "artwork"] {
            for ext in ["jpg", "jpeg", "png", "webp"] {
                let folderImg = dir.appendingPathComponent("\(name).\(ext)")
                if fm.fileExists(atPath: folderImg.path) {
                    return folderImg.path
                }
            }
        }
        return nil
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
