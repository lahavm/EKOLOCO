import AppKit
import SwiftUI

/// Refined, cohesive color palette designed for native macOS Light & Dark Mode.
public enum ThemePalette {
    // Source badges matching EKOLogic (slightly muted so they harmonize on native macOS backgrounds)
    public static let ytRed = Color(red: 0.878, green: 0.251, blue: 0.294)      // #E0404B
    public static let ndBlue = Color(red: 0.239, green: 0.494, blue: 0.910)     // #3D7EE8
    public static let localGreen = Color(red: 0.188, green: 0.651, blue: 0.369) // #30A65E

    public static func badgeColor(for source: TrackSource) -> Color {
        switch source {
        case .youtube: return ytRed
        case .navidrome: return ndBlue
        case .local: return localGreen
        }
    }

    public static func accent(for theme: AppTheme) -> Color {
        switch theme {
        case .appleMusic: return Color(red: 0.961, green: 0.188, blue: 0.290) // Refined Apple Music rose-red
        case .eco: return Color(red: 0.188, green: 0.651, blue: 0.369)        // Natural emerald
        case .violet: return Color(red: 0.545, green: 0.408, blue: 0.890)     // Softened muted violet
        case .catppuccin: return Color(red: 0.725, green: 0.592, blue: 0.902) // Subtle mauve
        }
    }
}

/// Reusable colored source badge (`YT`, `YT ↓`, `ND`, `LOCAL`).
public struct SourceBadge: View {
    public let track: Track
    @EnvironmentObject private var downloadManager: YouTubeDownloadManager

    public init(track: Track) {
        self.track = track
    }

    public var body: some View {
        let downloaded = downloadManager.isDownloaded(track)
        let label = track.source.badgeLabel(isDownloaded: downloaded)
        let color = ThemePalette.badgeColor(for: track.source)
        Text(label)
            .font(.system(size: 9, weight: .bold, design: .rounded))
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .foregroundColor(color)
            .background(color.opacity(0.14))
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
    }
}

/// Unified album/track cover artwork loader (local sidecar, embedded via Rust, or remote URL).
public struct ArtworkView: View {
    public let track: Track?
    public let coverURL: String?
    public let coverPath: String?
    public let size: CGFloat
    public var cornerRadius: CGFloat = 8

    @State private var localImage: NSImage?

    public init(track: Track, size: CGFloat, cornerRadius: CGFloat = 8) {
        self.track = track
        self.coverURL = track.coverURL
        self.coverPath = track.coverPath
        self.size = size
        self.cornerRadius = cornerRadius
    }

    public init(coverURL: String?, coverPath: String?, size: CGFloat, cornerRadius: CGFloat = 8) {
        self.track = nil
        self.coverURL = coverURL
        self.coverPath = coverPath
        self.size = size
        self.cornerRadius = cornerRadius
    }

    public var body: some View {
        ZStack {
            if let img = localImage {
                Image(nsImage: img)
                    .resizable()
                    .scaledToFill()
            } else if let urlStr = coverURL, let url = URL(string: urlStr) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    default:
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .shadow(color: .black.opacity(0.14), radius: size > 120 ? 12 : 3, y: size > 120 ? 6 : 2)
        .task(id: "\(coverPath ?? "")|\(track?.filePath ?? "")") {
            await loadLocal()
        }
    }

    private var placeholder: some View {
        ZStack {
            LinearGradient(
                colors: [Color.secondary.opacity(0.18), Color.secondary.opacity(0.08)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: "music.note")
                .font(.system(size: max(12, size * 0.34), weight: .light))
                .foregroundColor(.secondary)
        }
    }

    private static let imageCache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 120
        c.totalCostLimit = 64 * 1024 * 1024
        return c
    }()

    private func loadLocal() async {
        if let path = coverPath, !path.isEmpty {
            let key = "path:\(path)" as NSString
            if let cached = Self.imageCache.object(forKey: key) {
                localImage = cached
                return
            }
            if FileManager.default.fileExists(atPath: path),
               let img = NSImage(contentsOfFile: path) {
                Self.imageCache.setObject(img, forKey: key)
                localImage = img
                return
            }
        }
        if let filePath = track?.filePath, !filePath.isEmpty {
            let key = "embedded:\(filePath)" as NSString
            if let cached = Self.imageCache.object(forKey: key) {
                localImage = cached
                return
            }
            let loaded: NSImage? = await Task.detached(priority: .utility) {
                guard let uri = AudioEngineBridge.readCoverDataURI(path: filePath),
                      let comma = uri.firstIndex(of: ","),
                      let data = Data(base64Encoded: String(uri[uri.index(after: comma)...])) else {
                    return nil
                }
                return NSImage(data: data)
            }.value
            if let loaded {
                Self.imageCache.setObject(loaded, forKey: key)
            }
            localImage = loaded
        } else {
            localImage = nil
        }
    }
}
