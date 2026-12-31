import Foundation

/// Scans configured local music folders and `<Music>/EKOLOCO/YouTube Downloads`
/// using `eko-core::metadata::scan_music_folder` via `eko-ffi`.
public final class LocalLibraryService {
    public init() {}

    public func scan(folders: [String], downloadsDir: URL) async -> [Track] {
        await Task.detached(priority: .userInitiated) {
            var allPaths = Set<String>()
            var result: [Track] = []

            let dlPath = downloadsDir.standardizedFileURL.path
            var roots = folders
            if !roots.contains(dlPath) {
                roots.insert(dlPath, at: 0)
            }

            for folder in roots {
                let dtos = AudioEngineBridge.scanMusicFolder(path: folder)
                for dto in dtos {
                    guard allPaths.insert(dto.path).inserted else { continue }
                    let isFromDownloads = dto.path.hasPrefix(dlPath)
                    let fileURL = URL(fileURLWithPath: dto.path)
                    let ext = fileURL.pathExtension.lowercased()
                    let stem = fileURL.deletingPathExtension().lastPathComponent
                    let sidecar = Self.findSidecarCover(nextTo: fileURL)

                    let track = Track(
                        id: "local:\(dto.path)",
                        title: dto.title?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? stem,
                        artist: dto.artist?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? "Unknown Artist",
                        album: dto.album?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? (isFromDownloads ? "YouTube Downloads" : "Local Library"),
                        albumArtist: dto.albumArtist,
                        trackNumber: dto.track.map { Int($0) },
                        duration: dto.duration,
                        source: isFromDownloads ? .youtube : .local,
                        filePath: dto.path,
                        coverPath: sidecar,
                        bitrate: dto.bitrate.map { Int($0) },
                        sampleRate: dto.sampleRate.map { Int($0) },
                        channels: dto.channels.map { Int($0) },
                        codec: ext.isEmpty ? nil : ext,
                        replayGainTrackDb: dto.rgTrackGain.map { Double($0) },
                        replayGainAlbumDb: dto.rgAlbumGain.map { Double($0) },
                        replayGainTrackPeak: dto.rgTrackPeak.map { Double($0) },
                        replayGainAlbumPeak: dto.rgAlbumPeak.map { Double($0) },
                        isDownloaded: isFromDownloads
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
