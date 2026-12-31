import SwiftUI

/// Alive Apple Music–style Home view with crisp dividers, hover play overlays on cards,
/// Recently Played shelf, Saved Offline YouTube tracks, and Suggested tracks.
public struct HomeView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var playlistStore: PlaylistStore

    public init() {}

    public var body: some View {
        let l = settings.l10n
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(l.home)
                            .font(.system(size: 32, weight: .bold))
                        Spacer()
                        Button {
                            Task { await appState.refreshAllSources() }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 13, weight: .medium))
                        }
                        .buttonStyle(.borderless)
                        .foregroundColor(.secondary)
                    }
                    Divider()
                }

                if !appState.navidromeOnline {
                    HStack(spacing: 10) {
                        Image(systemName: "wifi.slash")
                            .foregroundColor(.orange)
                        Text(l.navidromeOfflineBanner)
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color.orange.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                // Recently Played
                if !playlistStore.recentlyPlayed.isEmpty {
                    sectionHeader(l.recentlyPlayed)
                    horizontalTrackShelf(Array(playlistStore.recentlyPlayed.prefix(12)))
                    Divider()
                }

                // Artists Shelf
                let homeArtists = featuredArtists
                if !homeArtists.isEmpty {
                    sectionHeader(l.artists)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 18) {
                            ForEach(homeArtists, id: \.name) { artist in
                                VStack(spacing: 7) {
                                    ArtworkView(track: artist.sampleTrack, size: 104, cornerRadius: 52)
                                    Text(artist.name)
                                        .font(.system(size: 13, weight: .semibold))
                                        .lineLimit(1)
                                }
                                .frame(width: 112)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    appState.openArtist(artist.name)
                                }
                            }
                        }
                        .padding(.bottom, 4)
                    }
                    Divider()
                }

                // Albums Shelf
                let homeAlbums = Array(appState.allAlbums.prefix(12))
                if !homeAlbums.isEmpty {
                    sectionHeader(l.albums)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 18) {
                            ForEach(homeAlbums) { album in
                                VStack(alignment: .leading, spacing: 6) {
                                    ZStack(alignment: .topLeading) {
                                        ArtworkView(
                                            coverURL: album.coverURL,
                                            coverPath: album.coverPath,
                                            size: 150,
                                            cornerRadius: 9
                                        )
                                        Text(album.source.badgeLabel(isDownloaded: album.tracks.contains(where: \.isDownloaded)))
                                            .font(.system(size: 9, weight: .bold, design: .rounded))
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 2)
                                            .foregroundColor(ThemePalette.badgeColor(for: album.source))
                                            .background(ThemePalette.badgeColor(for: album.source).opacity(0.16))
                                            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                            .padding(7)
                                    }
                                    Text(album.name)
                                        .font(.system(size: 13, weight: .semibold))
                                        .lineLimit(1)
                                    Text(album.artist)
                                        .font(.system(size: 12))
                                        .foregroundColor(.secondary)
                                        .lineLimit(1)
                                }
                                .frame(width: 150)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    appState.selectedAlbum = album
                                }
                            }
                        }
                        .padding(.bottom, 4)
                    }
                    Divider()
                }

                // Saved Offline (YouTube Downloads)
                if !appState.downloadedTracks.isEmpty {
                    sectionHeader(l.downloadedSongs)
                    horizontalTrackShelf(Array(appState.downloadedTracks.prefix(12)))
                    Divider()
                }

                // Suggested For You
                let suggestions = suggestedTracks
                if !suggestions.isEmpty {
                    sectionHeader(l.suggestedForYou)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 168, maximum: 205), spacing: 20)], spacing: 24) {
                        ForEach(suggestions.prefix(12)) { track in
                            MediaHoverCard(track: track, size: 170) {
                                appState.playTrack(track, in: suggestions)
                            }
                            .contextMenu {
                                TrackContextMenu(track: track)
                            }
                        }
                    }
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: "music.note.house")
                            .font(.system(size: 42, weight: .light))
                            .foregroundColor(.secondary)
                        Text(l.noLocalTracks)
                            .foregroundColor(.secondary)
                        Button(l.openSettings) {
                            appState.showSettingsSheet = true
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 70)
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 22)
        }
    }

    private var featuredArtists: [(name: String, sampleTrack: Track)] {
        let pool = playlistStore.recentlyPlayed + appState.localTracks + appState.navidromeTracks
        var seen = Set<String>()
        var result: [(name: String, sampleTrack: Track)] = []
        for track in pool {
            let name = track.artist.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, seen.insert(name.lowercased()).inserted else { continue }
            result.append((name: name, sampleTrack: track))
            if result.count >= 12 { break }
        }
        return result
    }

    private var suggestedTracks: [Track] {
        if appState.navidromeOnline && !appState.navidromeTracks.isEmpty {
            return Array(appState.navidromeTracks.prefix(12))
        }
        var pool = appState.youtubeSuggestions
        if pool.isEmpty {
            pool = appState.localTracks.shuffled()
        } else {
            pool.append(contentsOf: appState.localTracks.prefix(6))
        }
        return Array(pool.prefix(12))
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 20, weight: .bold))
    }

    private func horizontalTrackShelf(_ tracks: [Track]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 18) {
                ForEach(tracks) { track in
                    MediaHoverCard(track: track, size: 162) {
                        appState.playTrack(track, in: tracks)
                    }
                    .frame(width: 162)
                    .contextMenu {
                        TrackContextMenu(track: track)
                    }
                }
            }
            .padding(.bottom, 6)
        }
    }
}

/// Apple Music–style artwork card with hover play overlay and subtle shadow lift.
private struct MediaHoverCard: View {
    let track: Track
    let size: CGFloat
    let onPlay: () -> Void

    @State private var isHovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ZStack(alignment: .bottomLeading) {
                ArtworkView(track: track, size: size, cornerRadius: 9)

                // Top-left source badge
                VStack {
                    HStack {
                        SourceBadge(track: track)
                            .padding(7)
                        Spacer()
                    }
                    Spacer()
                }

                // Bottom-left hover play button (Apple Music signature interaction)
                if isHovering {
                    Button(action: onPlay) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 34, height: 34)
                            .background(.ultraThinMaterial, in: Circle())
                            .overlay(Circle().strokeBorder(.white.opacity(0.25), lineWidth: 0.5))
                    }
                    .buttonStyle(.plain)
                    .padding(10)
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
                }
            }
            .scaleEffect(isHovering ? 1.015 : 1.0)
            .animation(.easeOut(duration: 0.16), value: isHovering)

            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Text(track.artist)
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovering = hovering
        }
        .onTapGesture(perform: onPlay)
    }
}
