import SwiftUI

/// Time-synced & word-by-word lyrics view with Apple Music–style distance blur,
/// spring scroll centering, subtle accent glow, and animated instrumental dots.
public struct LyricsView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var settings: SettingsStore

    public init() {}

    public var body: some View {
        let l = settings.l10n
        let posMs = Int(appState.position * 1000)

        VStack(spacing: 0) {
            if let track = appState.currentTrack {
                HStack(spacing: 14) {
                    ArtworkView(track: track, size: 48, cornerRadius: 8)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title).font(.headline).lineLimit(1)
                        Text(track.artist).font(.subheadline).foregroundColor(.secondary).lineLimit(1)
                    }
                    Spacer()
                    if let lyrics = appState.currentLyrics {
                        Text(lyrics.byWord ? l.syncedWordByWord : (lyrics.synced ? l.syncedLines : l.unsyncedLyrics))
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.secondary.opacity(0.12))
                            .clipShape(Capsule())
                    }
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 14)

                Divider()
            }

            if appState.isLoadingLyrics {
                VStack(spacing: 10) {
                    ProgressView()
                    Text(l.loadingLyrics).foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let lyrics = appState.currentLyrics, !lyrics.lines.isEmpty {
                let activeIndex = activeLineIndex(in: lyrics, posMs: posMs)
                let songIsHebrew = lyrics.lines.contains(where: \.isHebrew)
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 22) {
                            Spacer(minLength: 48)
                            ForEach(Array(lyrics.lines.enumerated()), id: \.offset) { idx, line in
                                let dist = activeIndex.map { abs(idx - $0) } ?? 0
                                lyricLineView(
                                    line: line,
                                    isActive: idx == activeIndex,
                                    distance: dist,
                                    posMs: posMs,
                                    synced: lyrics.synced,
                                    songIsHebrew: songIsHebrew
                                )
                                .id(idx)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    if lyrics.synced {
                                        appState.seek(to: Double(line.startMs) / 1000.0)
                                    }
                                }
                            }
                            Spacer(minLength: 90)
                        }
                        .padding(.horizontal, 40)
                    }
                    .onChange(of: activeIndex) { newIdx in
                        if let newIdx {
                            withAnimation(.spring(response: 0.50, dampingFraction: 0.84)) {
                                proxy.scrollTo(newIdx, anchor: .center)
                            }
                        }
                    }
                }
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "quote.bubble")
                        .font(.system(size: 40))
                        .foregroundColor(.secondary)
                    Text(l.noLyrics)
                        .foregroundColor(.secondary)
                    HStack(spacing: 10) {
                        if let track = appState.currentTrack {
                            Button {
                                appState.loadLyrics(for: track, forceOnline: true)
                            } label: {
                                Label("Search Online", systemImage: "magnifyingglass")
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                        }
                        if !settings.enableOnlineArtistInfo {
                            Button(l.openSettings) {
                                appState.showSettingsSheet = true
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func activeLineIndex(in lyrics: CachedLyrics, posMs: Int) -> Int? {
        guard lyrics.synced else { return nil }
        for (i, line) in lyrics.lines.enumerated() {
            if posMs >= line.startMs && posMs < line.endMs {
                return i
            }
        }
        return lyrics.lines.lastIndex(where: { $0.startMs <= posMs })
    }

    @ViewBuilder
    private func lyricLineView(
        line: LyricLine,
        isActive: Bool,
        distance: Int,
        posMs: Int,
        synced: Bool,
        songIsHebrew: Bool
    ) -> some View {
        let accent = ThemePalette.accent(for: settings.theme)
        let isHebrew = line.isHebrew || songIsHebrew
        let alignRight = isHebrew || line.isRightAligned
        // Use explicit physical LTR coordinates on the outer frame so .trailing is always
        // the physical right edge regardless of app UI language.
        let frameAlignment: Alignment = alignRight ? .trailing : .leading
        let scaleAnchor: UnitPoint = alignRight ? .trailing : .leading

        let lineOpacity: Double = {
            guard synced else { return 0.90 }
            switch distance {
            case 0: return 1.0
            case 1: return 0.58
            case 2: return 0.36
            default: return 0.22
            }
        }()

        let blurRadius: CGFloat = {
            guard synced && !isActive else { return 0 }
            return min(1.8, CGFloat(distance - 1) * 0.6 + 0.35)
        }()

        Group {
            if line.isInstrumental {
                InstrumentalDotsView(isActive: isActive, accent: accent)
                    .padding(.vertical, 6)
            } else {
                wordFlowText(line: line, isActive: isActive, posMs: posMs, synced: synced, accent: accent)
                    .font(.system(size: isActive ? 30 : 23, weight: isActive ? .bold : .semibold, design: .rounded))
                    .multilineTextAlignment(isHebrew ? .leading : (alignRight ? .trailing : .leading))
                    .environment(\.layoutDirection, isHebrew ? .rightToLeft : .leftToRight)
                    .shadow(color: isActive ? accent.opacity(0.28) : .clear, radius: isActive ? 10 : 0, x: 0, y: 0)
                    .opacity(lineOpacity)
                    .blur(radius: blurRadius)
                    .scaleEffect(isActive ? 1.02 : 0.95, anchor: scaleAnchor)
                    .offset(y: isActive ? -2 : 0)
                    .animation(.spring(response: 0.42, dampingFraction: 0.80), value: isActive)
                    .animation(.easeOut(duration: 0.28), value: distance)
            }
        }
        .frame(maxWidth: .infinity, alignment: frameAlignment)
        .environment(\.layoutDirection, .leftToRight)
    }

    private func wordFlowText(line: LyricLine, isActive: Bool, posMs: Int, synced: Bool, accent: Color) -> Text {
        guard synced && isActive else {
            return Text(line.fullText)
                .foregroundColor(.primary)
        }
        var combined = Text("")
        for (i, word) in line.words.enumerated() {
            let prefix = i == 0 ? "" : " "
            let spoken = posMs >= word.startMs
            let isCurrentWord = spoken && posMs < word.endMs
            let color: Color = isCurrentWord ? accent : (spoken ? .primary : .primary.opacity(0.38))
            let piece = Text(prefix + word.text)
                .foregroundColor(color)
            combined = combined + piece
        }
        return combined
    }
}

/// Subtle animated pulsing dots during instrumental breaks.
private struct InstrumentalDotsView: View {
    let isActive: Bool
    let accent: Color

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.08, paused: !isActive)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            HStack(spacing: 7) {
                ForEach(0..<3, id: \.self) { i in
                    let wave = isActive ? (sin(t * 3.8 + Double(i) * 0.9) * 0.5 + 0.5) : 0.0
                    Circle()
                        .fill(isActive ? accent.opacity(0.55 + wave * 0.45) : Color.secondary.opacity(0.30))
                        .frame(width: 9, height: 9)
                        .scaleEffect(isActive ? (0.85 + wave * 0.35) : 1.0)
                }
            }
        }
    }
}
