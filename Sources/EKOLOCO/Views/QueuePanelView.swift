import SwiftUI

public struct QueuePanelView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var settings: SettingsStore

    public init() {}

    public var body: some View {
        let l = settings.l10n
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(l.queue)
                    .font(.headline)
                Spacer()
                if !appState.queue.isEmpty {
                    Button(l.clearQueue) {
                        appState.clearQueue()
                    }
                    .font(.caption)
                    .buttonStyle(.borderless)
                }
            }
            .padding(14)

            Divider()

            if appState.queue.isEmpty {
                Text(l.emptyQueue)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(appState.queue) { track in
                        let isCurrent = appState.currentTrack?.id == track.id
                        HStack(spacing: 8) {
                            Image(systemName: "line.3.horizontal")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(.secondary.opacity(0.6))
                            ArtworkView(track: track, size: 32, cornerRadius: 5)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(track.title)
                                    .font(.caption.weight(isCurrent ? .bold : .regular))
                                    .foregroundColor(isCurrent ? ThemePalette.accent(for: settings.theme) : .primary)
                                    .lineLimit(1)
                                Text(track.artist)
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            SourceBadge(track: track)
                        }
                        .padding(.vertical, 1)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            appState.playTrack(track, in: appState.queue)
                        }
                    }
                    .onMove { source, destination in
                        appState.moveQueueItems(from: source, to: destination)
                    }
                    .onDelete { offsets in
                        appState.removeFromQueue(at: offsets)
                    }
                }
                .listStyle(.inset)
                .transaction { txn in
                    // Keep drag-to-reorder snappy without extra implicit layout animations
                    txn.animation = nil
                }
            }
        }
    }
}
