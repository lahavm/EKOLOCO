import SwiftUI

public struct YouTubeView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var playlistStore: PlaylistStore

    public init() {}

    public var body: some View {
        let l = settings.l10n

        if !settings.enableYouTube {
            VStack(spacing: 16) {
                Image(systemName: "hand.raised.fill")
                    .font(.system(size: 42))
                    .foregroundColor(.secondary)
                Text(l.ytDisabledNotice)
                    .multilineTextAlignment(.center)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: 420)
                Button(l.openSettings) {
                    appState.showSettingsSheet = true
                }
                .buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 12) {
                    Text(l.youtube)
                        .font(.largeTitle.bold())

                    HStack(spacing: 10) {
                        TextField(l.ytSearchPlaceholder, text: $appState.youtubeSearchQuery)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit {
                                Task { await appState.searchYouTube(appState.youtubeSearchQuery) }
                            }
                        Button {
                            Task { await appState.searchYouTube(appState.youtubeSearchQuery) }
                        } label: {
                            if appState.isSearchingYouTube {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "magnifyingglass")
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(appState.isSearchingYouTube)
                    }

                    if !settings.recentYouTubeSearches.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(settings.recentYouTubeSearches, id: \.self) { term in
                                    Button(term) {
                                        appState.youtubeSearchQuery = term
                                        Task { await appState.searchYouTube(term) }
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                }
                            }
                        }
                    }
                }
                .padding(24)

                Divider()

                if !appState.youtubeResults.isEmpty {
                    TrackTableView(title: "", tracks: appState.youtubeResults, showSourceFilter: false, showHeader: false)
                } else if !playlistStore.youtubeFavorites.isEmpty {
                    TrackTableView(title: l.favorites, tracks: playlistStore.youtubeFavorites, showSourceFilter: false, showHeader: true)
                } else if !appState.downloadedTracks.isEmpty {
                    TrackTableView(title: l.downloadedSongs, tracks: appState.downloadedTracks, showSourceFilter: false, showHeader: true)
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "play.rectangle")
                            .font(.system(size: 38))
                            .foregroundColor(.secondary)
                        Text(l.ytSearchPlaceholder)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
    }
}
