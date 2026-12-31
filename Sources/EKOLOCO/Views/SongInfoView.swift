import SwiftUI

/// Native macOS Song Info sheet triggered from the right-click context menu.
/// Shows source, file type/codec, audio quality (bitrate, sample rate, lossless/lossy),
/// duration, and local file location if saved offline.
public struct SongInfoView: View {
    public let track: Track
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var downloadManager: YouTubeDownloadManager
    @Environment(\.dismiss) private var dismiss

    public init(track: Track) {
        self.track = track
    }

    private var sourceName: String {
        switch track.source {
        case .local: return "Local Files"
        case .navidrome: return "Navidrome"
        case .youtube: return "YouTube Music"
        }
    }

    private var localFilePath: String? {
        if let p = track.filePath, !p.isEmpty { return p }
        if let vid = track.videoId, let url = downloadManager.localURL(for: vid) { return url.path }
        if let sid = track.subsonicId, let url = downloadManager.localNavidromeURL(for: sid) { return url.path }
        return nil
    }

    private var fileTypeText: String {
        if let path = localFilePath {
            let ext = URL(fileURLWithPath: path).pathExtension.uppercased()
            if !ext.isEmpty { return ext }
        }
        if let codec = track.codec, !codec.isEmpty {
            return codec.uppercased()
        }
        switch track.source {
        case .youtube: return "AAC / M4A"
        case .navidrome: return "Stream"
        case .local: return "Unknown"
        }
    }

    private var qualitySummary: String {
        var parts: [String] = []
        if let bitrate = track.bitrate, bitrate > 0 {
            let kbps = bitrate > 2000 ? bitrate / 1000 : bitrate
            parts.append("\(kbps) kbps")
        }
        if let sr = track.sampleRate, sr > 0 {
            let khz = Double(sr) / 1000.0
            let formatted = khz.truncatingRemainder(dividingBy: 1) == 0
                ? "\(Int(khz)) kHz"
                : String(format: "%.1f kHz", khz)
            parts.append(formatted)
        }
        let kind = track.isLossySource ? "Lossy" : "Lossless"
        if parts.isEmpty {
            return track.source == .youtube ? "AAC (~128–256 kbps, Lossy)" : kind
        }
        return "\(parts.joined(separator: " · ")) (\(kind))"
    }

    public var body: some View {
        let l = settings.l10n
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                ArtworkView(track: track, size: 64, cornerRadius: 8)
                VStack(alignment: .leading, spacing: 3) {
                    Text(track.title)
                        .font(.title3.weight(.semibold))
                        .lineLimit(2)
                    Text(track.artist)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                    if !track.album.isEmpty {
                        Text(track.album)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
            }
            .padding(20)

            Divider()

            Form {
                infoRow(label: "Source", value: sourceName)
                infoRow(label: "File Type", value: fileTypeText)
                infoRow(label: "Quality", value: qualitySummary)
                infoRow(label: "Duration", value: track.formattedDuration)
                if let num = track.trackNumber {
                    infoRow(label: "Track #", value: String(num))
                }
                infoRow(
                    label: "Status",
                    value: localFilePath != nil ? "Saved Offline" : "Streaming"
                )
                if let path = localFilePath {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Location")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Text(path)
                            .font(.caption.monospaced())
                            .foregroundColor(.primary)
                            .textSelection(.enabled)
                            .lineLimit(3)
                    }
                    .padding(.vertical, 2)
                }
            }
            .formStyle(.grouped)

            Divider()

            HStack {
                Spacer()
                Button(l.done) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                .buttonStyle(.borderedProminent)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .frame(width: 460, height: 430)
    }

    private func infoRow(label: String, value: String) -> some View {
        HStack {
            Text(label)
                .foregroundColor(.secondary)
            Spacer()
            Text(value)
                .textSelection(.enabled)
                .multilineTextAlignment(.trailing)
        }
    }
}
