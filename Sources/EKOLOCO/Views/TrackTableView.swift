import SwiftUI

public struct TrackTableView: View {
    public let title: String
    public let tracks: [Track]
    public var showSourceFilter: Bool = true
    public var showHeader: Bool = true
    public var emptyMessage: String? = nil

    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var downloadManager: YouTubeDownloadManager

    public init(
        title: String,
        tracks: [Track],
        showSourceFilter: Bool = true,
        showHeader: Bool = true,
        emptyMessage: String? = nil
    ) {
        self.title = title
        self.tracks = tracks
        self.showSourceFilter = showSourceFilter
        self.showHeader = showHeader
        self.emptyMessage = emptyMessage
    }

    public var body: some View {
        let l = settings.l10n
        VStack(alignment: .leading, spacing: 0) {
            if showHeader {
                HStack {
                    Text(title)
                        .font(.largeTitle.bold())
                    Spacer()
                    if showSourceFilter {
                        SourceFilterBar()
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 18)
            }

            if tracks.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "music.note")
                        .font(.system(size: 36))
                        .foregroundColor(.secondary)
                    Text(emptyMessage ?? "No tracks")
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(tracks) { track in
                        TrackRowView(track: track, context: tracks)
                            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                    }
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
            }
        }
    }
}

public struct TrackRowView: View {
    public let track: Track
    public let context: [Track]

    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var playlistStore: PlaylistStore
    @EnvironmentObject private var downloadManager: YouTubeDownloadManager

    public init(track: Track, context: [Track]) {
        self.track = track
        self.context = context
    }

    public var body: some View {
        let isCurrent = appState.currentTrack?.id == track.id
        let isDownloading = track.videoId.map { downloadManager.activeDownloads.contains($0) } ?? false
        let isDownloaded = downloadManager.isDownloaded(track)

        HStack(spacing: 12) {
            ArtworkView(track: track, size: 36, cornerRadius: 6)

            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .font(.body.weight(isCurrent ? .semibold : .regular))
                    .foregroundColor(isCurrent ? ThemePalette.accent(for: settings.theme) : .primary)
                    .lineLimit(1)
                Button {
                    appState.openArtist(track.artist)
                } label: {
                    Text(track.artist)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                .buttonStyle(.plain)
            }
            .frame(minWidth: 180, maxWidth: .infinity, alignment: .leading)

            Text(track.album)
                .font(.caption)
                .foregroundColor(.secondary)
                .lineLimit(1)
                .frame(width: 160, alignment: .leading)

            HStack(spacing: 6) {
                SourceBadge(track: track)
                if isDownloaded {
                    Text(settings.l10n.saved)
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(ThemePalette.ytRed)
                }
            }
            .frame(width: 96, alignment: .leading)

            // Like / Favorite heart button for any source
            Button {
                playlistStore.toggleFavorite(track)
            } label: {
                let liked = playlistStore.isFavorite(track)
                Image(systemName: liked ? "heart.fill" : "heart")
                    .font(.system(size: 13))
                    .foregroundColor(liked ? ThemePalette.accent(for: settings.theme) : .secondary.opacity(0.6))
            }
            .buttonStyle(.plain)
            .frame(width: 24)

            // Side download button arrow for YouTube & Navidrome tracks
            if (track.source == .youtube && track.videoId != nil) || (track.source == .navidrome && track.subsonicId != nil) {
                if downloadManager.isDownloading(track) {
                    ProgressView()
                        .controlSize(.small)
                        .frame(width: 24)
                } else if isDownloaded {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(ThemePalette.badgeColor(for: track.source))
                        .frame(width: 24)
                } else {
                    Button {
                        appState.downloadTrack(track)
                    } label: {
                        Image(systemName: "arrow.down.circle")
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                    .frame(width: 24)
                }
            } else {
                Spacer().frame(width: 24)
            }

            Text(track.formattedDuration)
                .font(.caption.monospacedDigit())
                .foregroundColor(.secondary)
                .frame(width: 46, alignment: .trailing)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            appState.playTrack(track, in: context)
        }
        .contextMenu {
            TrackContextMenu(track: track)
        }
    }
}

/// Shared right-click context menu for adding tracks to mixed playlists, queue, or downloading from YouTube.
public struct TrackContextMenu: View {
    public let track: Track

    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var playlistStore: PlaylistStore
    @EnvironmentObject private var downloadManager: YouTubeDownloadManager

    public init(track: Track) {
        self.track = track
    }

    public var body: some View {
        let l = settings.l10n

        Button(l.playNext) {
            appState.playNext(track)
        }
        Button(l.addToQueue) {
            appState.addToQueue(track)
        }
        Button("Go to Artist") {
            appState.openArtist(track.artist)
        }
        Button("Song Info") {
            appState.inspectedTrack = track
        }

        Divider()

        Menu(l.addToPlaylist) {
            if playlistStore.playlists.isEmpty {
                Button(l.newPlaylist) {
                    let pl = playlistStore.createPlaylist(name: "Playlist \(playlistStore.playlists.count + 1)")
                    playlistStore.addTrack(track, to: pl.id)
                }
            } else {
                ForEach(playlistStore.playlists) { pl in
                    Button(pl.name) {
                        playlistStore.addTrack(track, to: pl.id)
                    }
                }
            }
        }

        Button(playlistStore.isFavorite(track) ? "Remove from Favorites" : l.favorites) {
            playlistStore.toggleFavorite(track)
        }

        if track.source == .youtube, track.videoId != nil {
            Divider()
            if downloadManager.isDownloaded(track) {
                Button(l.removeDownload, role: .destructive) {
                    appState.removeDownload(track)
                }
            } else {
                Button(l.downloadFromYT) {
                    appState.downloadYouTubeTrack(track)
                }
            }
        }
    }
}
