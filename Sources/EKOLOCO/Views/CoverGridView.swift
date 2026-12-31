import SwiftUI

public struct CoverGridView: View {
    public let albums: [AlbumItem]
    public var showSourceFilter: Bool = true

    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var settings: SettingsStore

    public init(albums: [AlbumItem], showSourceFilter: Bool = true) {
        self.albums = albums
        self.showSourceFilter = showSourceFilter
    }

    public var body: some View {
        let l = settings.l10n
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Text(l.albums)
                        .font(.largeTitle.bold())
                    Spacer()
                    if showSourceFilter {
                        SourceFilterBar()
                    }
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 165, maximum: 210), spacing: 20)], spacing: 24) {
                    ForEach(albums) { album in
                        VStack(alignment: .leading, spacing: 6) {
                            ZStack(alignment: .topLeading) {
                                ArtworkView(
                                    coverURL: album.coverURL,
                                    coverPath: album.coverPath,
                                    size: 165,
                                    cornerRadius: 10
                                )
                                Text(album.source.badgeLabel(isDownloaded: album.tracks.contains(where: \.isDownloaded)))
                                    .font(.system(size: 9, weight: .bold, design: .rounded))
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 2)
                                    .foregroundColor(ThemePalette.badgeColor(for: album.source))
                                    .background(ThemePalette.badgeColor(for: album.source).opacity(0.16))
                                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                    .padding(6)
                            }
                            Text(album.name)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                            Text(album.artist)
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            appState.selectedAlbum = album
                        }
                        .contextMenu {
                            Button(l.playAll) {
                                Task {
                                    let t = await appState.loadAlbumTracks(for: album)
                                    if let first = t.first { appState.playTrack(first, in: t) }
                                }
                            }
                            if album.source == .youtube || album.tracks.contains(where: { $0.source == .youtube && $0.videoId != nil }) {
                                Button("Download Album") {
                                    appState.downloadAlbum(album.tracks)
                                }
                            }
                        }
                    }
                }
            }
            .padding(24)
        }
    }
}

public struct SourceFilterBar: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var settings: SettingsStore

    public init() {}

    public var body: some View {
        let l = settings.l10n
        HStack(spacing: 6) {
            filterPill(title: l.allSources, source: nil, color: .secondary)
            filterPill(title: "LOCAL", source: .local, color: ThemePalette.localGreen)
            filterPill(title: "ND", source: .navidrome, color: ThemePalette.ndBlue)
            filterPill(title: "YT", source: .youtube, color: ThemePalette.ytRed)
        }
    }

    private func filterPill(title: String, source: TrackSource?, color: Color) -> some View {
        let isSelected = appState.sourceFilter == source
        return Button {
            appState.sourceFilter = source
        } label: {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .foregroundColor(isSelected ? .white : color)
                .background(isSelected ? color : color.opacity(0.12))
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
