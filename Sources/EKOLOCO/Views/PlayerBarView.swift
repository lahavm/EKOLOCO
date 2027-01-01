import SwiftUI

/// Responsive, native macOS bottom player bar with theme-colored speaker icon.
public struct PlayerBarView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var playlistStore: PlaylistStore
    @State private var isScrubbing = false
    @State private var scrubValue: Double = 0
    @State private var isHoveringLCD = false

    public init() {}

    public var body: some View {
        let l = settings.l10n
        let accent = ThemePalette.accent(for: settings.theme)

        HStack(spacing: 12) {
            // Left: transport controls (never clipped)
            HStack(spacing: 10) {
                Button {
                    appState.shuffleEnabled.toggle()
                } label: {
                    Image(systemName: "shuffle")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(appState.shuffleEnabled ? accent : .secondary)
                }
                .buttonStyle(.plain)

                Button {
                    appState.previousTrack()
                } label: {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 13))
                        .foregroundColor(.primary)
                }
                .buttonStyle(.plain)

                Button {
                    appState.togglePlayPause()
                } label: {
                    Image(systemName: appState.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(.primary)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)

                Button {
                    appState.nextTrack()
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 13))
                        .foregroundColor(.primary)
                }
                .buttonStyle(.plain)

                Button {
                    let next = (appState.repeatMode.rawValue + 1) % AppState.RepeatMode.allCases.count
                    appState.repeatMode = AppState.RepeatMode(rawValue: next) ?? .off
                } label: {
                    Image(systemName: appState.repeatMode == .one ? "repeat.1" : "repeat")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(appState.repeatMode != .off ? accent : .secondary)
                }
                .buttonStyle(.plain)
            }
            .fixedSize()
            .layoutPriority(1)

            // Center: flexible LCD pill
            lcdCenterPill(accent: accent)
                .frame(minWidth: 160, maxWidth: 460)
                .layoutPriority(0)
                .onHover { hovering in
                    isHoveringLCD = hovering
                }

            // Right: Volume (theme-colored speaker), Lyrics (opens inside Now Playing), Queue
            HStack(spacing: 10) {
                HStack(spacing: 4) {
                    Image(systemName: settings.volume == 0 ? "speaker.slash.fill" : (settings.volume < 0.5 ? "speaker.wave.1.fill" : "speaker.wave.3.fill"))
                        .font(.system(size: 11))
                        .foregroundColor(settings.volume == 0 ? .secondary : accent)
                    Slider(value: $settings.volume, in: 0...1)
                        .frame(width: 68)
                        .controlSize(.mini)
                }

                Button {
                    appState.selectedAlbum = nil
                    if appState.selectedTab == .nowPlaying {
                        appState.showLyricsInNowPlaying.toggle()
                    } else {
                        appState.showLyricsInNowPlaying = true
                        appState.selectedTab = .nowPlaying
                    }
                } label: {
                    let active = appState.selectedTab == .nowPlaying && appState.showLyricsInNowPlaying
                    Image(systemName: active ? "quote.bubble.fill" : "quote.bubble")
                        .font(.system(size: 13))
                        .foregroundColor(active ? accent : .secondary)
                }
                .buttonStyle(.plain)
                .help(l.lyrics)

                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        appState.showQueuePanel.toggle()
                    }
                } label: {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(appState.showQueuePanel ? accent : .secondary)
                }
                .buttonStyle(.plain)
                .help(l.queue)
            }
            .fixedSize()
            .layoutPriority(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(height: 58)
        .background(.bar)
        .environment(\.layoutDirection, .leftToRight)
    }

    private func lcdCenterPill(accent: Color) -> some View {
        let dur = max(1, appState.duration)
        let displayedPos = isScrubbing ? scrubValue : min(appState.position, dur)
        let progress = max(0, min(1, displayedPos / dur))

        return HStack(spacing: 8) {
            if let track = appState.currentTrack {
                ArtworkView(track: track, size: 38, cornerRadius: 5)
                    .onTapGesture {
                        appState.selectedAlbum = nil
                        appState.selectedArtistName = nil
                        appState.selectedTab = .nowPlaying
                    }

                VStack(spacing: 2) {
                    HStack(spacing: 5) {
                        Text(track.title)
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(1)
                        SourceBadge(track: track)
                    }
                    HStack(spacing: 4) {
                        Text(track.artist)
                        if !track.album.isEmpty {
                            Text("—")
                            Text(track.album)
                        }
                    }
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)
                    .lineLimit(1)

                    ZStack(alignment: .leading) {
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(Color.primary.opacity(0.12))
                                    .frame(height: 3)
                                Capsule()
                                    .fill(accent)
                                    .frame(width: geo.size.width * progress, height: 3)
                            }
                            .frame(maxHeight: .infinity, alignment: .center)
                        }
                        if isHoveringLCD || isScrubbing {
                            Slider(
                                value: Binding(
                                    get: { displayedPos },
                                    set: { newVal in scrubValue = newVal }
                                ),
                                in: 0...dur,
                                onEditingChanged: { editing in
                                    isScrubbing = editing
                                    if !editing {
                                        appState.seek(to: scrubValue)
                                    }
                                }
                            )
                            .controlSize(.mini)
                        }
                    }
                    .frame(height: 10)
                }
                .frame(maxWidth: .infinity)

                let liked = playlistStore.isFavorite(track)
                Button {
                    playlistStore.toggleFavorite(track)
                } label: {
                    Image(systemName: liked ? "heart.fill" : "heart")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(liked ? accent : .secondary)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(liked ? "Remove from Favorites" : settings.l10n.favorites)

                Text(formatTime(displayedPos))
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundColor(.secondary)
                    .fixedSize()
            } else {
                Spacer(minLength: 0)
                Image(systemName: "music.note")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary.opacity(0.5))
                Text("EKOLOCO")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.secondary.opacity(0.7))
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .frame(height: 44)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.05))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            guard appState.currentTrack != nil else { return }
            appState.selectedAlbum = nil
            appState.selectedArtistName = nil
            appState.selectedTab = .nowPlaying
        }
        .contextMenu {
            if let track = appState.currentTrack {
                TrackContextMenu(track: track)
            }
        }
    }

    private func formatTime(_ secs: Double) -> String {
        guard secs.isFinite && secs > 0 else { return "0:00" }
        let s = Int(secs)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
