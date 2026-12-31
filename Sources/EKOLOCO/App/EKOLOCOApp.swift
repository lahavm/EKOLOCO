import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    var onWillTerminate: (() -> Void)?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Required when launching via `swift run` (unbundled binary) so keyboard focus
        // works properly inside search boxes, text fields, and Settings.
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    func applicationWillTerminate(_ notification: Notification) {
        onWillTerminate?()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct EKOLOCOApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var appState = AppState()

    var body: some Scene {
        WindowGroup("EKOLOCO") {
            ContentView()
                .environmentObject(appState)
                .environmentObject(appState.settings)
                .environmentObject(appState.playlistStore)
                .environmentObject(appState.downloadManager)
                .environment(\.layoutDirection, appState.settings.language.layoutDirection)
                .tint(ThemePalette.accent(for: appState.settings.theme))
                .frame(minWidth: 960, minHeight: 620)
                .onAppear {
                    appDelegate.onWillTerminate = { [weak appState] in
                        Task { @MainActor in
                            appState?.shutdown()
                        }
                    }
                }
        }
        .commands {
            CommandMenu("Playback") {
                Button(appState.isPlaying ? "Pause" : "Play") {
                    appState.togglePlayPause()
                }
                .keyboardShortcut("p", modifiers: [.command, .option])

                Button("Next Track") {
                    appState.nextTrack()
                }
                .keyboardShortcut(.rightArrow, modifiers: .command)

                Button("Previous Track") {
                    appState.previousTrack()
                }
                .keyboardShortcut(.leftArrow, modifiers: .command)

                Divider()

                Button("Toggle Queue") {
                    appState.showQueuePanel.toggle()
                }
                .keyboardShortcut("u", modifiers: [.command, .option])

                Button("Show Lyrics") {
                    appState.selectedAlbum = nil
                    appState.selectedArtistName = nil
                    appState.showLyricsInNowPlaying = true
                    appState.selectedTab = .nowPlaying
                }
                .keyboardShortcut("l", modifiers: [.command, .shift])
            }
        }

        Settings {
            SettingsView()
                .environmentObject(appState)
                .environmentObject(appState.settings)
                .environment(\.layoutDirection, appState.settings.language.layoutDirection)
                .tint(ThemePalette.accent(for: appState.settings.theme))
        }
    }
}
