import SwiftUI
import UniformTypeIdentifiers

/// Unified mixed playlists view allowing Local, Navidrome, and YouTube tracks in the same list (Feature #4).
public struct PlaylistsView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var playlistStore: PlaylistStore

    @State private var showingNewSheet = false
    @State private var newName = ""
    @State private var newDesc = ""
    @State private var renamingPlaylist: UnifiedPlaylist?
    @State private var dropTargetPlaylistId: String?

    public init() {}

    public var body: some View {
        let l = settings.l10n
        HStack(spacing: 0) {
            // Left list of playlists
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(l.playlists)
                        .font(.title2.bold())
                    Spacer()
                    Button {
                        newName = ""
                        newDesc = ""
                        showingNewSheet = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .buttonStyle(.borderless)
                }
                .padding(16)

                Divider()

                if playlistStore.playlists.isEmpty {
                    Text(l.noPlaylists)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .padding(16)
                    Spacer()
                } else {
                    List(playlistStore.playlists, selection: $appState.selectedPlaylistId) { pl in
                        HStack {
                            ArtworkView(coverURL: pl.coverURL, coverPath: pl.coverPath, size: 36, cornerRadius: 6)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(pl.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                                Text("\(pl.tracks.count)").font(.caption2).foregroundColor(.secondary)
                            }
                            Spacer()
                        }
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(dropTargetPlaylistId == pl.id
                                      ? ThemePalette.accent(for: settings.theme).opacity(0.18)
                                      : Color.clear)
                        )
                        .tag(pl.id)
                        .onDrop(
                            of: [TrackDragDrop.contentType],
                            isTargeted: Binding(
                                get: { dropTargetPlaylistId == pl.id },
                                set: { targeted in
                                    if targeted {
                                        dropTargetPlaylistId = pl.id
                                    } else if dropTargetPlaylistId == pl.id {
                                        dropTargetPlaylistId = nil
                                    }
                                }
                            )
                        ) { providers in
                            dropTrack(from: providers, into: pl.id)
                        }
                        .contextMenu {
                            Button(l.renamePlaylist) {
                                renamingPlaylist = pl
                            }
                            Button(l.deletePlaylist, role: .destructive) {
                                playlistStore.deletePlaylist(id: pl.id)
                                if appState.selectedPlaylistId == pl.id {
                                    appState.selectedPlaylistId = playlistStore.playlists.first?.id
                                }
                            }
                        }
                    }
                    .listStyle(.inset)
                }
            }
            .frame(width: 240)

            Divider()

            // Selected playlist tracks
            if let active = playlistStore.playlists.first(where: { $0.id == appState.selectedPlaylistId }) ?? playlistStore.playlists.first {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .bottom, spacing: 18) {
                        ArtworkView(coverURL: active.coverURL, coverPath: active.coverPath, size: 120, cornerRadius: 10)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(active.name).font(.largeTitle.bold())
                            if !active.description.isEmpty {
                                Text(active.description).foregroundColor(.secondary)
                            }
                            HStack(spacing: 10) {
                                Button {
                                    if let first = active.tracks.first {
                                        appState.playTrack(first, in: active.tracks)
                                    }
                                } label: {
                                    Label(l.playAll, systemImage: "play.fill")
                                }
                                .buttonStyle(.borderedProminent)
                                .disabled(active.tracks.isEmpty)

                                Button {
                                    let shuffled = active.tracks.shuffled()
                                    if let first = shuffled.first {
                                        appState.playTrack(first, in: shuffled)
                                    }
                                } label: {
                                    Label(l.shuffle, systemImage: "shuffle")
                                }
                                .buttonStyle(.bordered)
                                .disabled(active.tracks.isEmpty)
                            }
                        }
                        Spacer()
                        Menu {
                            Button(l.renamePlaylist) {
                                renamingPlaylist = active
                            }
                            Button(l.deletePlaylist, role: .destructive) {
                                playlistStore.deletePlaylist(id: active.id)
                                appState.selectedPlaylistId = playlistStore.playlists.first?.id
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                                .font(.title3)
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }
                    .padding(24)

                    Divider()

                    List {
                        ForEach(active.tracks) { track in
                            TrackRowView(
                                track: track,
                                context: active.tracks,
                                isDraggable: false,
                                onRemoveFromPlaylist: {
                                    playlistStore.removeTrack(id: track.id, from: active.id)
                                }
                            )
                        }
                        .onDelete { offsets in
                            playlistStore.removeTrack(at: offsets, from: active.id)
                        }
                        .onMove { source, destination in
                            playlistStore.moveTracks(from: source, to: destination, in: active.id)
                        }
                    }
                    .listStyle(.inset(alternatesRowBackgrounds: true))
                }
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "list.bullet.rectangle")
                        .font(.system(size: 40))
                        .foregroundColor(.secondary)
                    Button(l.newPlaylist) {
                        newName = ""
                        newDesc = ""
                        showingNewSheet = true
                    }
                    .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .sheet(isPresented: $showingNewSheet) {
            VStack(alignment: .leading, spacing: 14) {
                Text(l.newPlaylist).font(.headline)
                TextField(l.title, text: $newName)
                    .textFieldStyle(.roundedBorder)
                TextField("Description", text: $newDesc)
                    .textFieldStyle(.roundedBorder)
                HStack {
                    Spacer()
                    Button("Cancel") { showingNewSheet = false }
                    Button("Create") {
                        let created = playlistStore.createPlaylist(name: newName.isEmpty ? "New Playlist" : newName, description: newDesc)
                        appState.selectedPlaylistId = created.id
                        showingNewSheet = false
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(20)
            .frame(width: 340)
        }
        .sheet(item: $renamingPlaylist) { pl in
            RenamePlaylistSheet(playlist: pl) { newName in
                playlistStore.renamePlaylist(id: pl.id, to: newName)
            }
        }
    }

    private func dropTrack(from providers: [NSItemProvider], into playlistId: String) -> Bool {
        TrackDragDrop.loadTrack(from: providers) { track in
            guard let track else { return }
            playlistStore.addTrack(track, to: playlistId)
        }
    }
}

/// Shared rename sheet used from both Playlists and the sidebar playlist list.
struct RenamePlaylistSheet: View {
    let playlist: UnifiedPlaylist
    let onSave: (String) -> Void

    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss
    @State private var name: String

    init(playlist: UnifiedPlaylist, onSave: @escaping (String) -> Void) {
        self.playlist = playlist
        self.onSave = onSave
        _name = State(initialValue: playlist.name)
    }

    var body: some View {
        let l = settings.l10n
        VStack(alignment: .leading, spacing: 14) {
            Text(l.renamePlaylist).font(.headline)
            TextField(l.playlistName, text: $name)
                .textFieldStyle(.roundedBorder)
                .onSubmit { save() }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button(l.rename) { save() }
                    .buttonStyle(.borderedProminent)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 340)
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        onSave(trimmed)
        dismiss()
    }
}
