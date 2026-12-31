import SwiftUI

/// Native macOS sidebar where the selected tab uses the exact active theme accent color,
/// and the Bit-Perfect status seal sits on the bottom-left (like EKOLogic).
public struct SidebarView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var playlistStore: PlaylistStore
    @State private var showSignalPopover = false

    public init() {}

    public var body: some View {
        let l = settings.l10n
        let accent = ThemePalette.accent(for: settings.theme)
        // Lyrics lives inside Now Playing; hide YouTube Music tab when Innertube is disabled
        let visibleTabs = settings.sidebarOrder.filter {
            $0 != .lyrics &&
            ($0 != .youtube || settings.enableYouTube) &&
            !settings.hiddenTabs.contains($0)
        }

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

            List {
                Section(l.librarySection) {
                ForEach(visibleTabs) { tab in
                    let isSelected = appState.selectedTab == tab && appState.selectedAlbum == nil && appState.selectedArtistName == nil
                    Button {
                        appState.selectedAlbum = nil
                        appState.selectedArtistName = nil
                        appState.selectedTab = tab
                    } label: {
                        Label(tab.title(l), systemImage: tab.systemImage)
                            .foregroundColor(isSelected ? .white : .primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 2)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(isSelected ? accent : Color.clear)
                            .padding(.horizontal, 6)
                    )
                    .contextMenu {
                        Button(l.hideTab, role: .destructive) {
                            settings.hideTab(tab)
                            if appState.selectedTab == tab,
                               let first = visibleTabs.first(where: { $0 != tab }) {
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
                .onMove { source, destination in
                    let moved = source.map { visibleTabs[$0] }
                    let targetTab = destination < visibleTabs.count ? visibleTabs[destination] : nil
                    var order = settings.sidebarOrder
                    order.removeAll { moved.contains($0) }
                    if let targetTab, let idx = order.firstIndex(of: targetTab) {
                        order.insert(contentsOf: moved, at: idx)
                    } else {
                        order.append(contentsOf: moved)
                    }
                    settings.sidebarOrder = order
                }
            }

            if !playlistStore.playlists.isEmpty {
                Section(l.playlistsSection) {
                    ForEach(playlistStore.playlists) { pl in
                        let isSelected = appState.selectedTab == .playlists && appState.selectedPlaylistId == pl.id && appState.selectedAlbum == nil && appState.selectedArtistName == nil
                        Button {
                            appState.selectedAlbum = nil
                            appState.selectedArtistName = nil
                            appState.selectedPlaylistId = pl.id
                            appState.selectedTab = .playlists
                        } label: {
                            Label(pl.name, systemImage: "music.note.list")
                                .foregroundColor(isSelected ? .white : .primary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 2)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(isSelected ? accent : Color.clear)
                                .padding(.horizontal, 6)
                        )
                    }
                }
            }

            }
            .listStyle(.sidebar)

            Divider()
                .opacity(0.6)

            // Pinned bottom-left footer: Bit-Perfect seal, Navidrome status, and Settings
            VStack(alignment: .leading, spacing: 10) {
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
    }
}
