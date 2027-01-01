import SwiftUI

/// Unified Now Playing view with large cover art, clickable artist link,
/// Like & Download actions, real-time 32-band FFT spectrum visualizer,
/// Signal Path seal, and integrated live word-by-word synced lyrics panel.
public struct NowPlayingView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var playlistStore: PlaylistStore
    @EnvironmentObject private var downloadManager: YouTubeDownloadManager
    @State private var showSignalPopover = false

    public init() {}

    public var body: some View {
        let l = settings.l10n
        if let track = appState.currentTrack {
            let accent = ThemePalette.accent(for: settings.theme)
            let liked = playlistStore.isFavorite(track)
            let isDownloadable = track.source == .youtube || track.source == .navidrome
            let isDownloaded = downloadManager.isDownloaded(track)
            let isDownloading = downloadManager.isDownloading(track)

            HStack(spacing: 0) {
                    // Left column: artwork, metadata, actions, signal path, FFT visualizer
                    VStack(spacing: 20) {
                        Spacer()

                        ArtworkView(track: track, size: appState.showLyricsInNowPlaying ? 280 : 340, cornerRadius: 14)

                        VStack(spacing: 6) {
                            Text(track.title)
                                .font(.system(size: 24, weight: .bold))
                                .multilineTextAlignment(.center)
                                .lineLimit(2)
                            let artistNames = ArtistNames.split(track.artist)
                            HStack(spacing: 0) {
                                ForEach(Array(artistNames.enumerated()), id: \.offset) { idx, name in
                                    Button {
                                        appState.openArtist(name)
                                    } label: {
                                        Text(name)
                                            .font(.system(size: 17, weight: .medium))
                                            .foregroundColor(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                    if idx < artistNames.count - 1 {
                                        Text(", ")
                                            .font(.system(size: 17, weight: .medium))
                                            .foregroundColor(.secondary)
                                    }
                                }
                            }
                            .lineLimit(2)
                            if !track.album.isEmpty {
                                Text(track.album)
                                    .font(.subheadline)
                                    .foregroundColor(.secondary.opacity(0.8))
                            }
                        }

                        // Badges + Like & Download buttons
                        HStack(spacing: 10) {
                            SourceBadge(track: track)
                            Button {
                                showSignalPopover.toggle()
                            } label: {
                                SignalPathBadgeView(report: appState.bitPerfectReport)
                            }
                            .buttonStyle(.plain)
                            .popover(isPresented: $showSignalPopover) {
                                SignalPathPopover(report: appState.bitPerfectReport)
                            }

                            Button {
                                playlistStore.toggleFavorite(track)
                            } label: {
                                Image(systemName: liked ? "heart.fill" : "heart")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundColor(liked ? accent : .secondary)
                                    .frame(width: 28, height: 28)
                                    .background(Color.primary.opacity(0.07), in: Circle())
                            }
                            .buttonStyle(.plain)
                            .help(liked ? "Remove from Favorites" : l.favorites)

                            if isDownloadable {
                                if isDownloading {
                                    HStack(spacing: 5) {
                                        ProgressView()
                                            .controlSize(.mini)
                                        Text("Saving…")
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundColor(.secondary)
                                    }
                                    .padding(.horizontal, 10)
                                    .frame(height: 28)
                                    .background(Color.primary.opacity(0.07), in: Capsule())
                                } else {
                                    Button {
                                        if isDownloaded {
                                            appState.removeDownload(track)
                                        } else {
                                            appState.downloadTrack(track)
                                        }
                                    } label: {
                                        HStack(spacing: 5) {
                                            Image(systemName: isDownloaded ? "checkmark.circle.fill" : "arrow.down.circle")
                                                .font(.system(size: 14, weight: .semibold))
                                                .foregroundColor(isDownloaded ? accent : .secondary)
                                            Text(isDownloaded ? l.saved : "Download")
                                                .font(.system(size: 11, weight: .semibold))
                                                .foregroundColor(isDownloaded ? .primary : .secondary)
                                        }
                                        .padding(.horizontal, 10)
                                        .frame(height: 28)
                                        .background(Color.primary.opacity(0.07), in: Capsule())
                                    }
                                    .buttonStyle(.plain)
                                    .help(isDownloaded ? l.removeDownload : "Download")
                                }
                            }
                        }

                        // Real-time 32-band FFT spectrum visualizer from eko-core
                        SpectrumVisualizerView(
                            bands: appState.spectrumBands,
                            color: accent
                        )
                        .frame(maxWidth: 420, minHeight: 46, maxHeight: 46)
                        .padding(.top, 4)

                        Spacer()
                    }
                    .padding(28)
                    .frame(maxWidth: appState.showLyricsInNowPlaying ? 460 : .infinity, maxHeight: .infinity)

                    // Right column: live synced & word-by-word lyrics embedded right inside Now Playing
                    if appState.showLyricsInNowPlaying {
                        Divider()
                            .opacity(0.5)
                        LyricsView()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .transition(.opacity.combined(with: .move(edge: .trailing)))
                    }
                }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                GeometryReader { geo in
                    ArtworkView(
                        track: track,
                        size: max(geo.size.width, geo.size.height),
                        cornerRadius: 0
                    )
                    .blur(radius: 95)
                    .opacity(0.20)
                    .scaleEffect(1.3)
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
                }
                .allowsHitTesting(false)
            }
            .clipped()
        } else {
            VStack(spacing: 10) {
                Image(systemName: "waveform")
                    .font(.system(size: 44, weight: .light))
                    .foregroundColor(.secondary)
                Text(l.nowPlaying)
                    .font(.title3)
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// Smooth 32-band log-spaced FFT bar visualizer driven by `Engine::bands()`.
public struct SpectrumVisualizerView: View {
    public let bands: [Float]
    public let color: Color

    public init(bands: [Float], color: Color) {
        self.bands = bands
        self.color = color
    }

    public var body: some View {
        GeometryReader { geo in
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(Array(bands.enumerated()), id: \.offset) { _, mag in
                    let h = max(3, CGFloat(min(1, max(0, mag))) * geo.size.height)
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [color.opacity(0.95), color.opacity(0.35)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(height: h)
                        .animation(.linear(duration: 0.09), value: h)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
    }
}
