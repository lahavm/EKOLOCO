import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    var onWillTerminate: (() -> Void)?
    weak var appState: AppState?
    private var keyMonitor: Any?
    private var lastNonZeroVolume: Double = 0.8

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Required when launching via `swift run` (unbundled binary) so keyboard focus
        // works properly inside search boxes, text fields, and Settings.
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
        installKeyboardShortcuts()
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
        onWillTerminate?()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applyLayoutDirection(_ direction: LayoutDirection) {
        let isRTL = (direction == .rightToLeft)
        let appKitDir: NSUserInterfaceLayoutDirection = isRTL ? .rightToLeft : .leftToRight
        UserDefaults.standard.set(isRTL, forKey: "NSForceRightToLeftWritingDirection")
        UserDefaults.standard.set(isRTL, forKey: "AppleTextDirection")
        for window in NSApplication.shared.windows {
            window.contentView?.userInterfaceLayoutDirection = appKitDir
            window.contentView?.needsLayout = true
            window.invalidateShadow()
        }
    }

    private func isTypingInTextInput() -> Bool {
        guard let responder = NSApplication.shared.keyWindow?.firstResponder else { return false }
        return responder is NSTextView || responder is NSTextField
    }

    private func installKeyboardShortcuts() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let state = self.appState else { return event }
            let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            // Ignore shortcuts while typing in search/text fields or when Cmd/Ctrl is held
            if self.isTypingInTextInput() || mods.contains(.command) || mods.contains(.control) {
                return event
            }

            switch event.keyCode {
            case 49: // Space -> Play/Pause
                if event.isARepeat { return nil }
                Task { @MainActor in state.togglePlayPause() }
                return nil
            case 123: // Left arrow -> Seek backward
                let step: Double = mods.contains(.option) ? 10 : (mods.contains(.shift) ? 15 : 5)
                Task { @MainActor in state.seek(to: max(0, state.position - step)) }
                return nil
            case 124: // Right arrow -> Seek forward
                let step: Double = mods.contains(.option) ? 10 : (mods.contains(.shift) ? 15 : 5)
                Task { @MainActor in state.seek(to: min(max(state.duration, 0), state.position + step)) }
                return nil
            case 126: // Up arrow -> Volume up
                Task { @MainActor in state.settings.volume = min(1.0, state.settings.volume + 0.05) }
                return nil
            case 125: // Down arrow -> Volume down
                Task { @MainActor in state.settings.volume = max(0.0, state.settings.volume - 0.05) }
                return nil
            case 46: // M -> Mute / Unmute
                if event.isARepeat { return nil }
                Task { @MainActor in
                    if state.settings.volume > 0 {
                        self.lastNonZeroVolume = state.settings.volume
                        state.settings.volume = 0
                    } else {
                        state.settings.volume = self.lastNonZeroVolume
                    }
                }
                return nil
            default:
                return event
            }
        }
    }
}

@main
struct EKOLOCOApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var appState = AppState()

    var body: some Scene {
        WindowGroup("EKOLOCO") {
            ContentView()
                .id(appState.settings.language)
                .environmentObject(appState)
                .environmentObject(appState.settings)
                .environmentObject(appState.playlistStore)
                .environmentObject(appState.downloadManager)
                .environment(\.layoutDirection, appState.settings.language.layoutDirection)
                .tint(ThemePalette.accent(for: appState.settings.theme))
                .frame(minWidth: 960, minHeight: 620)
                .onAppear {
                    appDelegate.appState = appState
                    appDelegate.applyLayoutDirection(appState.settings.language.layoutDirection)
                    appDelegate.onWillTerminate = { [weak appState] in
                        Task { @MainActor in
                            appState?.shutdown()
                        }
                    }
                }
                .onChange(of: appState.settings.language) { newLang in
                    appDelegate.applyLayoutDirection(newLang.layoutDirection)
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

                Button("Seek Forward 10s") {
                    appState.seek(to: min(max(appState.duration, 0), appState.position + 10))
                }
                .keyboardShortcut(.rightArrow, modifiers: .option)

                Button("Seek Backward 10s") {
                    appState.seek(to: max(0, appState.position - 10))
                }
                .keyboardShortcut(.leftArrow, modifiers: .option)

                Divider()

                Button("Toggle Shuffle") {
                    appState.shuffleEnabled.toggle()
                }
                .keyboardShortcut("s", modifiers: .command)

                Button("Cycle Repeat") {
                    let next = (appState.repeatMode.rawValue + 1) % AppState.RepeatMode.allCases.count
                    appState.repeatMode = AppState.RepeatMode(rawValue: next) ?? .off
                }
                .keyboardShortcut("r", modifiers: .command)

                Divider()

                Button("Now Playing") {
                    appState.selectedAlbum = nil
                    appState.selectedArtistName = nil
                    appState.selectedTab = .nowPlaying
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])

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

                Button("Song Info") {
                    if let current = appState.currentTrack {
                        appState.inspectedTrack = current
                    }
                }
                .keyboardShortcut("i", modifiers: .command)
            }
        }

        Settings {
            SettingsView()
                .id(appState.settings.language)
                .environmentObject(appState)
                .environmentObject(appState.settings)
                .environmentObject(appState.playlistStore)
                .environmentObject(appState.downloadManager)
                .environment(\.layoutDirection, appState.settings.language.layoutDirection)
                .tint(ThemePalette.accent(for: appState.settings.theme))
        }
    }
}
