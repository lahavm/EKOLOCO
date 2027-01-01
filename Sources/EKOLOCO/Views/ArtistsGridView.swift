import SwiftUI

/// Grid of all artists across Local Files, Navidrome, and downloaded YouTube tracks.
public struct ArtistsGridView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var settings: SettingsStore

    private struct ArtistEntry: Identifiable {
        let id: String
        var name: String
        var trackCount: Int
        var albumCount: Int
        var sampleTrack: Track?
        var coverURL: String?
        var coverPath: String?
        var sources: Set<TrackSource>
    }

    public init() {}

    private var artists: [ArtistEntry] {
        var map: [String: ArtistEntry] = [:]

        // Local files, downloaded YouTube tracks, and any loaded Navidrome songs.
        let pool = appState.localTracks + appState.navidromeTracks
        for track in pool {
            let rawNames = ArtistNames.split(track.albumArtist ?? track.artist)
            let artistNames = rawNames.isEmpty ? ArtistNames.split(track.artist) : rawNames
            for name in artistNames {
                let key = name.lowercased()
                if var existing = map[key] {
                    existing.trackCount += 1
                    existing.sources.insert(track.source)
                    if existing.coverURL == nil && existing.coverPath == nil {
                        existing.coverURL = track.coverURL
                        existing.coverPath = track.coverPath
                        existing.sampleTrack = track
                    }
                    map[key] = existing
                } else {
                    map[key] = ArtistEntry(
                        id: key,
                        name: name,
                        trackCount: 1,
                        albumCount: 0,
                        sampleTrack: track,
                        coverURL: track.coverURL,
                        coverPath: track.coverPath,
                        sources: [track.source]
                    )
                }
            }
        }

        // Complete Navidrome artist directory via getArtists.
        for artist in appState.navidromeArtists {
            let splitNames = ArtistNames.split(artist.name)
            let targets = splitNames.isEmpty ? [artist.name] : splitNames
            for name in targets {
                let key = name.lowercased()
                if var existing = map[key] {
                    existing.albumCount = max(existing.albumCount, artist.albumCount)
                    existing.sources.insert(.navidrome)
                    if existing.sampleTrack == nil {
                        existing.coverURL = existing.coverURL ?? artist.artworkURL
                    } else if existing.coverURL == nil && existing.coverPath == nil {
                        existing.coverURL = artist.artworkURL
                    }
                    map[key] = existing
                } else {
                    map[key] = ArtistEntry(
                        id: key,
                        name: name,
                        trackCount: 0,
                        albumCount: artist.albumCount,
                        sampleTrack: nil,
                        coverURL: artist.artworkURL,
                        coverPath: nil,
                        sources: [.navidrome]
                    )
                }
            }
        }

        var list = Array(map.values)
        if let filter = appState.sourceFilter {
            list = list.filter { $0.sources.contains(filter) }
        }
        return list.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public var body: some View {
        let l = settings.l10n
        let list = artists

        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Text(l.artists)
                        .font(.largeTitle.bold())
                    Text("(\(list.count))")
                        .font(.title3)
                        .foregroundColor(.secondary)
                    Spacer()
                    SourceFilterBar()
                }

                if list.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "music.mic")
                            .font(.system(size: 38, weight: .light))
                            .foregroundColor(.secondary)
                        Text(l.noArtists)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 60)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 190), spacing: 20)], spacing: 24) {
                        ForEach(list) { artist in
                            VStack(spacing: 8) {
                                if let track = artist.sampleTrack {
                                    ArtworkView(track: track, size: 136, cornerRadius: 68)
                                } else {
                                    ArtworkView(
                                        coverURL: artist.coverURL,
                                        coverPath: artist.coverPath,
                                        size: 136,
                                        cornerRadius: 68
                                    )
                                }
                                Text(artist.name)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                                Text(subtitle(for: artist, l: l))
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            .contentShape(Rectangle())
                            .onTapGesture {
                                appState.openArtist(artist.name)
                            }
                        }
                    }
                }
            }
            .padding(24)
        }
    }

    private func subtitle(for artist: ArtistEntry, l: L10n) -> String {
        if artist.albumCount > 0 && artist.trackCount > 0 {
            return "\(artist.albumCount) \(l.albums) · \(artist.trackCount) \(l.tracks)"
        } else if artist.albumCount > 0 {
            return "\(artist.albumCount) \(l.albums)"
        } else {
            return "\(artist.trackCount) \(l.tracks)"
        }
    }
}
