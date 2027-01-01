import SwiftUI
import UniformTypeIdentifiers

/// Solid macOS sidebar where the selected tab uses the exact active theme accent color.
/// Built with ScrollView + LazyVStack so rows never suffer from macOS List `.sidebar`
/// transparency bleed-through or `.listRowBackground` selection artifacts.
public struct SidebarView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var playlistStore: PlaylistStore
    @State private var showSignalPopover = false
    @State private var renamingPlaylist: UnifiedPlaylist?
    @State private var dropTargetPlaylistId: String?
    @State private var hoveredRowId: String?

    public init() {}

    public var body: some View {
        let l = settings.l10n
        let accent = ThemePalette.accent(for: settings.theme)
        // Lyrics lives inside Now Playing; hide YouTube Music tab when Innertube is disabled.
        let visibleTabs = settings.sidebarOrder.filter {
            $0 != .lyrics &&
            ($0 != .youtube || settings.enableYouTube) &&
            !settings.hiddenTabs.contains($0)
        }
        let libraryTabs = visibleTabs.filter { [.home, .albums, .artists, .tracks].contains($0) }
        let sourceTabs = visibleTabs.filter { [.navidrome, .localFiles, .youtube].contains($0) }
        let collectionTabs = visibleTabs.filter { [.favorites, .playlists].contains($0) }
        let showsNowPlaying = visibleTabs.contains(.nowPlaying)

        VStack(spacing: 0) {
            EKOLOCOLogoHeader()

            // Search box directly below the logo
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.secondary)

                TextField(l.searchPlaceholder, text: $appState.searchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .onSubmit {
                        Task { await appState.performGlobalSearch() }
                    }

                if !appState.searchQuery.isEmpty {
                    Button {
                        appState.searchQuery = ""
                        appState.globalYouTubeMatches = []
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.primary.opacity(0.07))
            )
            .padding(.horizontal, 12)
            .padding(.top, 2)
            .padding(.bottom, 8)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    if !libraryTabs.isEmpty {
                        sidebarSection(l.librarySection) {
                            ForEach(libraryTabs) { tab in
                                sidebarTabRow(tab, visibleTabs: visibleTabs, accent: accent)
                            }
                        }
                    }

                    if !sourceTabs.isEmpty {
                        sidebarSection(l.sourcesSection) {
                            ForEach(sourceTabs) { tab in
                                sidebarTabRow(tab, visibleTabs: visibleTabs, accent: accent)
                            }
                        }
                    }

                    if !collectionTabs.isEmpty || !playlistStore.playlists.isEmpty {
                        sidebarSection(l.collectionsSection) {
                            ForEach(collectionTabs) { tab in
                                sidebarTabRow(tab, visibleTabs: visibleTabs, accent: accent)
                            }

                            ForEach(playlistStore.playlists) { pl in
                                playlistRow(pl, accent: accent, l: l)
                            }
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
            }

            Divider()
                .opacity(0.6)

            // Pinned footer: Now Playing, audio status, and Settings.
            VStack(alignment: .leading, spacing: 10) {
                if showsNowPlaying {
                    footerNowPlayingRow(visibleTabs: visibleTabs, accent: accent)
                }

                Button {
                    showSignalPopover.toggle()
                } label: {
                    SignalPathBadgeView(report: appState.bitPerfectReport)
                }
                .buttonStyle(.plain)
                .popover(isPresented: $showSignalPopover) {
                    SignalPathPopover(report: appState.bitPerfectReport)
                }

                HStack(spacing: 7) {
                    Circle()
                        .fill(appState.navidromeOnline ? ThemePalette.ndBlue : Color.secondary.opacity(0.45))
                        .frame(width: 7, height: 7)
                    Text(appState.navidromeOnline ? "Navidrome \(l.connected)" : "Navidrome \(l.disconnected)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }

                Button {
                    appState.showSettingsSheet = true
                } label: {
                    Label(l.settings, systemImage: "gearshape")
                        .font(.system(size: 13))
                        .foregroundColor(.primary)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if !settings.hiddenTabs.isEmpty {
                    Button {
                        settings.restoreAllTabs()
                    } label: {
                        Label(l.restoreTabs, systemImage: "arrow.uturn.backward")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .sheet(item: $renamingPlaylist) { pl in
            RenamePlaylistSheet(playlist: pl) { newName in
                playlistStore.renamePlaylist(id: pl.id, to: newName)
            }
            .environmentObject(settings)
        }
    }

    @ViewBuilder
    private func sidebarSection<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.secondary)
                .padding(.horizontal, 8)
                .padding(.bottom, 2)
            content()
        }
    }

    private func sidebarTabRow(_ tab: SidebarTab, visibleTabs: [SidebarTab], accent: Color) -> some View {
        let l = settings.l10n
        let rowId = "tab:\(tab.rawValue)"
        let isSelected: Bool = {
            guard appState.selectedTab == tab,
                  appState.selectedAlbum == nil,
                  appState.selectedArtistName == nil else { return false }
            // Only highlight the Playlists tab itself when no specific playlist is selected.
            if tab == .playlists {
                return appState.selectedPlaylistId == nil
            }
            return true
        }()
        let isHovered = hoveredRowId == rowId

        return Button {
            appState.selectedAlbum = nil
            appState.selectedArtistName = nil
            if tab == .playlists {
                appState.selectedPlaylistId = nil
            }
            appState.selectedTab = tab
        } label: {
            Label(tab.title(l), systemImage: tab.systemImage)
                .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                .foregroundColor(isSelected ? .white : .primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(isSelected ? accent : (isHovered ? Color.primary.opacity(0.06) : Color.clear))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            if hovering {
                hoveredRowId = rowId
            } else if hoveredRowId == rowId {
                hoveredRowId = nil
            }
        }
        .contextMenu {
            tabContextMenu(tab, visibleTabs: visibleTabs, l: l)
        }
    }

    private func playlistRow(_ pl: UnifiedPlaylist, accent: Color, l: L10n) -> some View {
        let rowId = "pl:\(pl.id)"
        let isSelected = appState.selectedTab == .playlists &&
            appState.selectedPlaylistId == pl.id &&
            appState.selectedAlbum == nil &&
            appState.selectedArtistName == nil
        let isDropTarget = dropTargetPlaylistId == pl.id
        let isHovered = hoveredRowId == rowId

        return Button {
            appState.selectedAlbum = nil
            appState.selectedArtistName = nil
            appState.selectedPlaylistId = pl.id
            appState.selectedTab = .playlists
        } label: {
            Label(pl.name, systemImage: "music.note.list")
                .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                .foregroundColor(isSelected ? .white : .primary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(
                            isDropTarget ? accent.opacity(0.28)
                            : isSelected ? accent
                            : isHovered ? Color.primary.opacity(0.06)
                            : Color.clear
                        )
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            if hovering {
                hoveredRowId = rowId
            } else if hoveredRowId == rowId {
                hoveredRowId = nil
            }
        }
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
            TrackDragDrop.loadTrack(from: providers) { track in
                guard let track else { return }
                playlistStore.addTrack(track, to: pl.id)
            }
        }
        .contextMenu {
            Button(l.renamePlaylist) {
                renamingPlaylist = pl
            }
            Button(l.deletePlaylist, role: .destructive) {
                playlistStore.deletePlaylist(id: pl.id)
                if appState.selectedPlaylistId == pl.id {
                    appState.selectedPlaylistId = nil
                }
            }
        }
    }

    private func footerNowPlayingRow(visibleTabs: [SidebarTab], accent: Color) -> some View {
        let l = settings.l10n
        let tab: SidebarTab = .nowPlaying
        let rowId = "tab:nowPlaying"
        let isSelected = appState.selectedTab == tab && appState.selectedAlbum == nil && appState.selectedArtistName == nil
        let isHovered = hoveredRowId == rowId

        return Button {
            appState.selectedAlbum = nil
            appState.selectedArtistName = nil
            appState.selectedTab = tab
        } label: {
            Label(tab.title(l), systemImage: tab.systemImage)
                .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                .foregroundColor(isSelected ? .white : .primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(isSelected ? accent : (isHovered ? Color.primary.opacity(0.06) : Color.clear))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            if hovering {
                hoveredRowId = rowId
            } else if hoveredRowId == rowId {
                hoveredRowId = nil
            }
        }
        .contextMenu {
            tabContextMenu(tab, visibleTabs: visibleTabs, l: l)
        }
    }

    @ViewBuilder
    private func tabContextMenu(_ tab: SidebarTab, visibleTabs: [SidebarTab], l: L10n) -> some View {
        Button(l.hideTab, role: .destructive) {
            settings.hideTab(tab)
            if appState.selectedTab == tab,
               let first = visibleTabs.first(where: { $0 != tab }) {
                appState.selectedAlbum = nil
                appState.selectedArtistName = nil
                appState.selectedTab = first
            }
        }
        if !settings.hiddenTabs.isEmpty {
            Button(l.restoreTabs) {
                settings.restoreAllTabs()
            }
        }
        Button(l.resetSidebar) {
            settings.resetSidebar()
        }
    }
}
