import SwiftUI

public struct AlbumDetailView: View {
    public let album: AlbumItem
    public let onBack: () -> Void

    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var settings: SettingsStore
    @State private var tracks: [Track] = []
    @State private var isLoading = false

    public init(album: AlbumItem, onBack: @escaping () -> Void) {
        self.album = album
        self.onBack = onBack
    }

    public var body: some View {
        let l = settings.l10n
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .bottom, spacing: 24) {
                Button(action: onBack) {
                    Image(systemName: "chevron.backward")
                        .font(.title3.weight(.semibold))
                }
                .buttonStyle(.borderless)
                .padding(.bottom, 8)

                ArtworkView(coverURL: album.coverURL, coverPath: album.coverPath, size: 170, cornerRadius: 12)

                VStack(alignment: .leading, spacing: 8) {
                    Text(album.source.badgeLabel(isDownloaded: tracks.contains(where: \.isDownloaded)))
                        .font(.caption2.bold())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .foregroundColor(ThemePalette.badgeColor(for: album.source))
                        .background(ThemePalette.badgeColor(for: album.source).opacity(0.14))
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))

                    Text(album.name)
                        .font(.largeTitle.bold())
                        .lineLimit(2)

                    let artistNames = ArtistNames.split(album.artist)
                    HStack(spacing: 0) {
                        ForEach(Array(artistNames.enumerated()), id: \.offset) { idx, name in
                            Button {
                                appState.openArtist(name)
                            } label: {
                                Text(name)
                                    .font(.title3)
                                    .foregroundColor(.secondary)
                            }
                            .buttonStyle(.plain)
                            if idx < artistNames.count - 1 {
                                Text(", ")
                                    .font(.title3)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                    .lineLimit(2)

                    if let year = album.year {
                        Text(String(year))
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }

                    HStack(spacing: 12) {
                        Button {
                            if let first = tracks.first {
                                appState.playTrack(first, in: tracks)
                            }
                        } label: {
                            Label(l.playAll, systemImage: "play.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(tracks.isEmpty)

                        Button {
                            let shuffled = tracks.shuffled()
                            if let first = shuffled.first {
                                appState.playTrack(first, in: shuffled)
                            }
                        } label: {
                            Label(l.shuffle, systemImage: "shuffle")
                        }
                        .buttonStyle(.bordered)
                        .disabled(tracks.isEmpty)

                        let dlTracks = tracks.filter {
                            ($0.source == .youtube && $0.videoId != nil) || ($0.source == .navidrome && $0.subsonicId != nil)
                        }
                        if album.source == .youtube || album.source == .navidrome || !dlTracks.isEmpty {
                            let allSaved = !dlTracks.isEmpty && dlTracks.allSatisfy { appState.downloadManager.isDownloaded($0) }
                            let anyActive = dlTracks.contains { appState.downloadManager.isDownloading($0) }

                            Button {
                                appState.downloadAlbum(dlTracks)
                            } label: {
                                if anyActive {
                                    Label(l.downloading, systemImage: "arrow.down.circle")
                                } else if allSaved {
                                    Label(l.saved, systemImage: "checkmark.circle.fill")
                                } else {
                                    Label("Download Album", systemImage: "arrow.down.circle")
                                }
                            }
                            .buttonStyle(.bordered)
                            .disabled(anyActive || allSaved || dlTracks.isEmpty)
                        }
                    }
                    .padding(.top, 4)
                }

                Spacer()
            }
            .padding(24)

            Divider()

            if isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                TrackTableView(title: "", tracks: tracks, showSourceFilter: false, showHeader: false)
            }
        }
        .task(id: album.id) {
            isLoading = album.tracks.isEmpty
            tracks = await appState.loadAlbumTracks(for: album)
            isLoading = false
        }
    }
}
