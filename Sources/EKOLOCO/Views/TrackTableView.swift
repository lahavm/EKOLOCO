import SwiftUI

public enum TrackSortOption: String, CaseIterable, Identifiable {
    case title = "Title"
    case artist = "Artist"
    case album = "Album"
    case dateAdded = "Date Added"
    case duration = "Duration"

    public var id: String { rawValue }
}

public struct TrackTableView: View {
    public let title: String
    public let tracks: [Track]
    public var showSourceFilter: Bool = true
    public var showHeader: Bool = true
    public var emptyMessage: String? = nil

    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var downloadManager: YouTubeDownloadManager

    @State private var sortOption: TrackSortOption = .title
    @State private var sortAscending: Bool = true
    @State private var downloadedOnly: Bool = false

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

    private var displayedTracks: [Track] {
        var list = tracks
        if downloadedOnly {
            list = list.filter { $0.isDownloaded || downloadManager.isDownloaded($0) }
        }
        list.sort { lhs, rhs in
            let order: ComparisonResult
            switch sortOption {
            case .title:
                order = lhs.title.localizedCaseInsensitiveCompare(rhs.title)
            case .artist:
                let a = lhs.artist.localizedCaseInsensitiveCompare(rhs.artist)
                order = a == .orderedSame ? lhs.title.localizedCaseInsensitiveCompare(rhs.title) : a
            case .album:
                let a = lhs.album.localizedCaseInsensitiveCompare(rhs.album)
                order = a == .orderedSame ? (lhs.trackNumber ?? 0) < (rhs.trackNumber ?? 0) ? .orderedAscending : .orderedDescending : a
            case .dateAdded:
                let lDate = effectiveDate(for: lhs)
                let rDate = effectiveDate(for: rhs)
                if lDate == rDate {
                    order = lhs.title.localizedCaseInsensitiveCompare(rhs.title)
                } else {
                    order = lDate < rDate ? .orderedAscending : .orderedDescending
                }
            case .duration:
                if lhs.duration == rhs.duration {
                    order = lhs.title.localizedCaseInsensitiveCompare(rhs.title)
                } else {
                    order = lhs.duration < rhs.duration ? .orderedAscending : .orderedDescending
                }
            }
            return sortAscending ? order == .orderedAscending : order == .orderedDescending
        }
        return list
    }

    private func effectiveDate(for track: Track) -> Date {
        if let d = track.dateAdded { return d }
        if let path = track.filePath,
           let attrs = try? FileManager.default.attributesOfItem(atPath: path),
           let mod = (attrs[.creationDate] as? Date) ?? (attrs[.modificationDate] as? Date) {
            return mod
        }
        return .distantPast
    }

    public var body: some View {
        let items = displayedTracks
        let accent = ThemePalette.accent(for: settings.theme)

        VStack(alignment: .leading, spacing: 0) {
            if showHeader {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(.largeTitle.bold())
                        Text("\(items.count) \(items.count == 1 ? "song" : "songs")")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }

                    Spacer()

                    if showSourceFilter {
                        Button {
                            downloadedOnly.toggle()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.down.circle.fill")
                                    .font(.system(size: 11))
                                Text("YT ↓")
                                    .font(.system(size: 11, weight: .semibold))
                            }
                            .foregroundColor(downloadedOnly ? .white : .secondary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(downloadedOnly ? accent : Color.primary.opacity(0.08))
                            )
                        }
                        .buttonStyle(.plain)
                        .help("Show only downloaded tracks")

                        SourceFilterBar()
                    }

                    Menu {
                        ForEach(TrackSortOption.allCases) { option in
                            Button {
                                if sortOption == option {
                                    sortAscending.toggle()
                                } else {
                                    sortOption = option
                                    sortAscending = (option != .dateAdded && option != .duration)
                                }
                            } label: {
                                if sortOption == option {
                                    Label(option.rawValue, systemImage: "checkmark")
                                } else {
                                    Text(option.rawValue)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.up.arrow.down")
                                .font(.system(size: 11, weight: .semibold))
                            Text(sortOption.rawValue)
                                .font(.system(size: 12, weight: .medium))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Color.primary.opacity(0.08))
                        )
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()

                    Button {
                        sortAscending.toggle()
                    } label: {
                        Image(systemName: sortAscending ? "arrow.up" : "arrow.down")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(.secondary)
                            .frame(width: 24, height: 24)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color.primary.opacity(0.07))
                            )
                    }
                    .buttonStyle(.plain)
                    .help(sortAscending ? "Ascending" : "Descending")
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
            }

            if items.isEmpty {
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
                    ForEach(items) { track in
                        TrackRowView(track: track, context: items)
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
    public let isDraggable: Bool
    public let onRemoveFromPlaylist: (() -> Void)?

    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var playlistStore: PlaylistStore
    @EnvironmentObject private var downloadManager: YouTubeDownloadManager

    public init(
        track: Track,
        context: [Track],
        isDraggable: Bool = true,
        onRemoveFromPlaylist: (() -> Void)? = nil
    ) {
        self.track = track
        self.context = context
        self.isDraggable = isDraggable
        self.onRemoveFromPlaylist = onRemoveFromPlaylist
    }

    public var body: some View {
        if isDraggable, let payload = TrackDragDrop.payload(for: track) {
            rowContent
                .onDrag { NSItemProvider(object: payload as NSString) }
        } else {
            rowContent
        }
    }

    private var rowContent: some View {
        let isCurrent = appState.currentTrack?.id == track.id
        let isDownloaded = downloadManager.isDownloaded(track)

        return HStack(spacing: 12) {
            ArtworkView(track: track, size: 36, cornerRadius: 6)

            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .font(.body.weight(isCurrent ? .semibold : .regular))
                    .foregroundColor(isCurrent ? ThemePalette.accent(for: settings.theme) : .primary)
                    .lineLimit(1)
                let artistNames = ArtistNames.split(track.artist)
                if artistNames.count > 1 {
                    HStack(spacing: 0) {
                        ForEach(Array(artistNames.enumerated()), id: \.offset) { idx, name in
                            Button {
                                appState.openArtist(name)
                            } label: {
                                Text(name)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            .buttonStyle(.plain)
                            if idx < artistNames.count - 1 {
                                Text(", ")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                    .lineLimit(1)
                } else {
                    Button {
                        appState.openArtist(artistNames.first ?? track.artist)
                    } label: {
                        Text(track.artist)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)
                }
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
            TrackContextMenu(track: track, onRemoveFromPlaylist: onRemoveFromPlaylist)
        }
    }
}

/// Shared right-click context menu for adding tracks to mixed playlists, queue, or downloading from YouTube.
public struct TrackContextMenu: View {
    public let track: Track
    public let onRemoveFromPlaylist: (() -> Void)?

    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var playlistStore: PlaylistStore
    @EnvironmentObject private var downloadManager: YouTubeDownloadManager

    public init(track: Track, onRemoveFromPlaylist: (() -> Void)? = nil) {
        self.track = track
        self.onRemoveFromPlaylist = onRemoveFromPlaylist
    }

    public var body: some View {
        let l = settings.l10n

        Button(l.playNext) {
            appState.playNext(track)
        }
        Button(l.addToQueue) {
            appState.addToQueue(track)
        }
        Button(l.createStation) {
            appState.createStation(from: track)
        }
        let artistNames = ArtistNames.split(track.artist)
        if artistNames.count > 1 {
            Menu("Go to Artist") {
                ForEach(artistNames, id: \.self) { name in
                    Button(name) {
                        appState.openArtist(name)
                    }
                }
            }
        } else {
            Button("Go to Artist") {
                appState.openArtist(artistNames.first ?? track.artist)
            }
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

        if let onRemoveFromPlaylist {
            Divider()
            Button(l.removeFromPlaylist, role: .destructive) {
                onRemoveFromPlaylist()
            }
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
