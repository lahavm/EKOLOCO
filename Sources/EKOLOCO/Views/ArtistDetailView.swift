import SwiftUI

/// Artist page modeled on EKOLogic: circular artist avatar, track/album counts,
/// Play All & Shuffle actions, biography paragraph + similar artists (via Navidrome
/// `getArtistInfo2`), Albums shelf, and full Tracks list.
public struct ArtistDetailView: View {
    public let artistName: String
    public let onBack: () -> Void

    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var settings: SettingsStore
    @State private var remoteTracks: [Track] = []
    @State private var remoteArtistAlbums: [AlbumItem] = []
    @State private var artistInfo: SubsonicClient.ArtistInfo? = nil
    @State private var ytmBio: String? = nil
    @State private var bioExpanded = false
    @State private var isLoading = false

    public init(artistName: String, onBack: @escaping () -> Void) {
        self.artistName = artistName
        self.onBack = onBack
    }

    private var matchingLocalAndND: [Track] {
        let pool = appState.localTracks + appState.navidromeTracks
        return pool.filter {
            ArtistNames.contains(artistName, in: $0.artist) ||
            ($0.albumArtist.map { ArtistNames.contains(artistName, in: $0) } ?? false)
        }
    }

    private var allArtistTracks: [Track] {
        var combined = matchingLocalAndND
        var seen = Set(combined.map(\.id))
        for t in remoteTracks where seen.insert(t.id).inserted {
            combined.append(t)
        }
        return combined
    }

    private var artistAlbums: [AlbumItem] {
        var combined: [AlbumItem] = []
        var seenIds = Set<String>()
        let pool = appState.allAlbums.filter {
            ArtistNames.contains(artistName, in: $0.artist)
        }
        for album in pool + remoteArtistAlbums where seenIds.insert(album.id).inserted {
            combined.append(album)
        }
        if !combined.isEmpty { return combined }
        let grouped = Dictionary(grouping: allArtistTracks.filter { !$0.album.isEmpty }) { $0.album }
        return grouped.compactMap { name, tracks in
            guard let first = tracks.first else { return nil }
            return AlbumItem(
                id: "artist-album:\(artistName):\(name)",
                name: name,
                artist: artistName,
                source: first.source,
                coverURL: first.coverURL,
                coverPath: tracks.compactMap(\.coverPath).first,
                year: nil,
                tracks: tracks
            )
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public var body: some View {
        let l = settings.l10n
        let tracks = allArtistTracks
        let albums = artistAlbums
        let heroTrack = tracks.first

        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                // Header
                HStack(alignment: .center, spacing: 22) {
                    Button(action: onBack) {
                        Image(systemName: "chevron.backward")
                            .font(.title3.weight(.semibold))
                    }
                    .buttonStyle(.borderless)

                    if let imgURL = artistInfo?.imageURL, !imgURL.isEmpty {
                        ArtworkView(coverURL: imgURL, coverPath: nil, size: 128, cornerRadius: 64)
                    } else if let hero = heroTrack {
                        ArtworkView(track: hero, size: 128, cornerRadius: 64)
                    } else {
                        Circle()
                            .fill(Color.secondary.opacity(0.16))
                            .frame(width: 128, height: 128)
                            .overlay(
                                Image(systemName: "person.fill")
                                    .font(.system(size: 48, weight: .light))
                                    .foregroundColor(.secondary)
                            )
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text(artistName)
                            .font(.largeTitle.bold())
                            .lineLimit(2)

                        Text("\(tracks.count) \(l.tracks) · \(albums.count) \(l.albums)")
                            .font(.subheadline)
                            .foregroundColor(.secondary)

                        HStack(spacing: 10) {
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

                            if isLoading {
                                ProgressView().controlSize(.small)
                            }
                        }
                        .padding(.top, 2)
                    }

                    Spacer()
                }
                .padding(.horizontal, 24)
                .padding(.top, 22)

                // Artist biography paragraph (Navidrome getArtistInfo2 → YouTube Music Innertube fallback)
                let bioText = artistInfo?.biography ?? ytmBio ?? (tracks.isEmpty ? nil : artistSummary(tracks: tracks, albums: albums))
                if let bio = bioText {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(bio)
                            .font(.callout)
                            .foregroundColor(.secondary)
                            .lineSpacing(3.5)
                            .lineLimit(bioExpanded ? nil : 3)
                            .frame(maxWidth: 700, alignment: .leading)

                        if bio.count > 180 {
                            Button(bioExpanded ? "Show less" : "Read more") {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    bioExpanded.toggle()
                                }
                            }
                            .font(.caption.weight(.semibold))
                            .buttonStyle(.plain)
                            .foregroundColor(ThemePalette.accent(for: settings.theme))
                        }

                        if let similar = artistInfo?.similarArtists, !similar.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    Text("Similar:")
                                        .font(.caption.weight(.semibold))
                                        .foregroundColor(.secondary)
                                    ForEach(similar, id: \.self) { sim in
                                        Button(sim) {
                                            appState.openArtist(sim)
                                        }
                                        .font(.caption)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 3)
                                        .background(Color.primary.opacity(0.07), in: Capsule())
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.top, 2)
                            }
                        }
                    }
                    .padding(.horizontal, 24)
                }

                // Albums Shelf
                if !albums.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(l.albums)
                            .font(.title2.bold())
                            .padding(.horizontal, 24)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 16) {
                                ForEach(albums) { album in
                                    VStack(alignment: .leading, spacing: 6) {
                                        ArtworkView(
                                            coverURL: album.coverURL,
                                            coverPath: album.coverPath,
                                            size: 148,
                                            cornerRadius: 10
                                        )
                                        Text(album.name)
                                            .font(.subheadline.weight(.semibold))
                                            .lineLimit(1)
                                        if let year = album.year {
                                            Text(String(year))
                                                .font(.caption)
                                                .foregroundColor(.secondary)
                                        }
                                    }
                                    .frame(width: 148)
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        appState.selectedAlbum = album
                                    }
                                }
                            }
                            .padding(.horizontal, 24)
                        }
                    }
                }

                // Tracks List
                VStack(alignment: .leading, spacing: 8) {
                    Text(l.tracks)
                        .font(.title2.bold())
                        .padding(.horizontal, 24)

                    if tracks.isEmpty && !isLoading {
                        Text("No tracks found for \(artistName).")
                            .foregroundColor(.secondary)
                            .padding(.horizontal, 24)
                    } else {
                        LazyVStack(spacing: 0) {
                            ForEach(tracks) { track in
                                TrackRowView(track: track, context: tracks)
                                    .padding(.horizontal, 20)
                                    .padding(.vertical, 4)
                                Divider().padding(.leading, 68)
                            }
                        }
                    }
                }
                .padding(.bottom, 24)
            }
        }
        .task(id: artistName) {
            isLoading = true
            bioExpanded = false
            artistInfo = nil
            ytmBio = nil
            remoteArtistAlbums = []
            var found: [Track] = []
            if appState.navidromeOnline {
                let cfg = SubsonicClient.Config(
                    baseURL: appState.settings.navidromeURL,
                    username: appState.settings.navidromeUser,
                    password: appState.settings.navidromePassword()
                )
                async let bioTask = appState.subsonic.fetchArtistInfo(config: cfg, artistName: artistName)
                async let songsTask = appState.subsonic.searchSongs(config: cfg, query: artistName, count: 100)
                if let artistId = appState.navidromeArtist(named: artistName)?.id {
                    remoteArtistAlbums = await appState.subsonic.fetchArtistAlbums(config: cfg, artistId: artistId)
                }
                artistInfo = await bioTask
                let ndHits = await songsTask
                found.append(contentsOf: ndHits.filter {
                    ArtistNames.contains(artistName, in: $0.artist) ||
                    ($0.albumArtist.map { ArtistNames.contains(artistName, in: $0) } ?? false)
                })
            }
            if appState.settings.enableYouTube {
                async let ytSongsTask = appState.ytm.searchSongs(query: artistName, language: appState.settings.language.rawValue)
                if artistInfo?.biography == nil && appState.settings.enableOnlineArtistInfo {
                    async let ytBioTask = appState.ytm.fetchArtistBio(artistName: artistName, language: appState.settings.language.rawValue)
                    let (ytHits, fetchedBio) = await (ytSongsTask, ytBioTask)
                    found.append(contentsOf: ytHits)
                    ytmBio = fetchedBio
                } else {
                    let ytHits = await ytSongsTask
                    found.append(contentsOf: ytHits)
                }
            }
            remoteTracks = found
            isLoading = false
        }
    }

    private func artistSummary(tracks: [Track], albums: [AlbumItem]) -> String {
        let sources = Set(tracks.map { track -> String in
            switch track.source {
            case .local: return "Local Files"
            case .navidrome: return "Navidrome"
            case .youtube: return "YouTube Music"
            }
        })
        let sourceList = sources.sorted().joined(separator: ", ")
        let years = albums.compactMap(\.year).sorted()
        let spanText: String
        if let first = years.first, let last = years.last, first != last {
            spanText = " spanning \(first)–\(last)"
        } else if let only = years.first {
            spanText = " from \(only)"
        } else {
            spanText = ""
        }
        let albumWord = albums.count == 1 ? "album" : "albums"
        let trackWord = tracks.count == 1 ? "track" : "tracks"
        if albums.isEmpty {
            return "\(artistName) has \(tracks.count) \(trackWord) available in your library (\(sourceList))."
        }
        return "\(artistName) has \(tracks.count) \(trackWord) across \(albums.count) \(albumWord)\(spanText), available from \(sourceList)."
    }
}
