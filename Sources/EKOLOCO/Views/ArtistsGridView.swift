import SwiftUI

/// Grid of all artists across Local Files, Navidrome, and downloaded YouTube tracks.
public struct ArtistsGridView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var settings: SettingsStore

    private struct ArtistEntry: Identifiable {
        let id: String
        let name: String
        let trackCount: Int
        let sampleTrack: Track
    }

    public init() {}

    private var artists: [ArtistEntry] {
        let pool = appState.localTracks + appState.navidromeTracks
        let grouped = Dictionary(grouping: pool) { ($0.albumArtist ?? $0.artist).trimmingCharacters(in: .whitespacesAndNewlines) }
        return grouped.compactMap { name, tracks in
            guard !name.isEmpty, let first = tracks.first else { return nil }
            return ArtistEntry(
                id: name.lowercased(),
                name: name,
                trackCount: tracks.count,
                sampleTrack: first
            )
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public var body: some View {
        let l = settings.l10n
        let list = artists

        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(l.artists)
                    .font(.largeTitle.bold())

                if list.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "music.mic")
                            .font(.system(size: 38, weight: .light))
                            .foregroundColor(.secondary)
                        Text(l.noLocalTracks)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 60)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 190), spacing: 20)], spacing: 24) {
                        ForEach(list) { artist in
                            VStack(spacing: 8) {
                                ArtworkView(track: artist.sampleTrack, size: 136, cornerRadius: 68)
                                Text(artist.name)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                                Text("\(artist.trackCount) \(l.tracks)")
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
}
