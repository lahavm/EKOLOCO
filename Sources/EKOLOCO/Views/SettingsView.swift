import AppKit
import SwiftUI

/// Comprehensive Settings view covering:
/// - Language (`English` / `עברית` with live RTL switch)
/// - Multi-theme switcher (`Apple Music` / `Eco` / `Violet` / `Catppuccin`)
/// - Audio output device, ReplayGain, Auto-skip, and 10-band Graphic EQ with presets
/// - Local music folders & YouTube downloads folder
/// - Navidrome connection (Keychain password + Ping test)
/// - Opt-in Privacy toggles (all default `false`)
public struct SettingsView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss

    @State private var navidromePassword = ""
    @State private var pingResult: Bool? = nil
    @State private var isPinging = false

    public init() {}

    public var body: some View {
        let l = settings.l10n
        VStack(spacing: 0) {
            HStack {
                Text(l.settings)
                    .font(.title3.weight(.semibold))
                Spacer()
                Button {
                    appState.showSettingsSheet = false
                    dismiss()
                } label: {
                    Text(l.done)
                        .font(.body.weight(.semibold))
                }
                .keyboardShortcut(.cancelAction)
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 10)

            Divider()

            TabView {
                generalTab(l)
                    .tabItem { Label(l.general, systemImage: "gearshape") }

                audioEQTab(l)
                    .tabItem { Label(l.audioAndEQ, systemImage: "slider.vertical.3") }

                navidromeTab(l)
                    .tabItem { Label(l.navidrome, systemImage: "server.rack") }

                privacyTab(l)
                    .tabItem { Label(l.privacy, systemImage: "hand.raised") }

                aboutTab(l)
                    .tabItem { Label(l.about, systemImage: "info.circle") }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .frame(minWidth: 660, minHeight: 540)
        .onAppear {
            navidromePassword = settings.navidromePassword()
        }
    }

    private func generalTab(_ l: L10n) -> some View {
        Form {
            Section(l.appearance) {
                Picker(l.language, selection: $settings.language) {
                    ForEach(AppLanguage.allCases) { lang in
                        Text(lang.displayName).tag(lang)
                    }
                }
                .pickerStyle(.segmented)

                Picker(l.theme, selection: $settings.theme) {
                    ForEach(AppTheme.allCases) { theme in
                        Text(theme.displayName).tag(theme)
                    }
                }
                .pickerStyle(.segmented)
            }

            Section(l.musicFolders) {
                ForEach(settings.localFolders, id: \.self) { folder in
                    HStack {
                        Text(folder).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button(role: .destructive) {
                            settings.localFolders.removeAll { $0 == folder }
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                    }
                }
                HStack {
                    Button(l.addFolder) { chooseMusicFolder() }
                    Button(l.rescan) {
                        Task { await appState.rescanLocalLibrary() }
                    }
                }
            }

            Section(l.downloadsFolder) {
                HStack {
                    Text(settings.downloadsDirectory.path)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Button(l.openFolder) {
                        NSWorkspace.shared.activateFileViewerSelecting([settings.downloadsDirectory])
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func audioEQTab(_ l: L10n) -> some View {
        Form {
            Section(l.outputDevice) {
                Picker(l.outputDevice, selection: $settings.outputDevice) {
                    Text(l.systemDefault).tag("")
                    ForEach(appState.availableDevices, id: \.self) { dev in
                        Text(dev).tag(dev)
                    }
                }

                Picker(l.replayGainMode, selection: $settings.replayGainMode) {
                    ForEach(ReplayGainSetting.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                Picker("Navidrome Download Quality", selection: $settings.navidromeDownloadQuality) {
                    ForEach(DownloadQuality.allCases) { q in
                        Text(q.label).tag(q)
                    }
                }

                Picker("YouTube Download Quality", selection: $settings.youtubeDownloadQuality) {
                    ForEach(YouTubeDownloadQuality.allCases) { q in
                        Text(q.label).tag(q)
                    }
                }

                Toggle(l.autoSkipUnavailable, isOn: $settings.autoSkipUnavailable)
            }

            Section(l.equalizer) {
                Toggle(l.eqEnabled, isOn: $settings.eqEnabled)

                HStack {
                    Picker(l.preset, selection: Binding(
                        get: { settings.eqPresetId },
                        set: { id in
                            if let preset = EqPreset.all.first(where: { $0.id == id }) {
                                settings.applyEqPreset(preset)
                            }
                        }
                    )) {
                        ForEach(EqPreset.all) { p in
                            Text(p.name).tag(p.id)
                        }
                    }
                    Button(l.flatReset) {
                        if let flat = EqPreset.all.first(where: { $0.id == "flat" }) {
                            settings.applyEqPreset(flat)
                        }
                    }
                }

                HStack {
                    Text("\(l.preamp): \(String(format: "%.1f dB", settings.eqPreamp))")
                        .font(.caption.monospacedDigit())
                        .frame(width: 120, alignment: .leading)
                    Slider(value: $settings.eqPreamp, in: -12...12, step: 0.5)
                }

                HStack(alignment: .bottom, spacing: 10) {
                    ForEach(0..<10, id: \.self) { idx in
                        VStack(spacing: 4) {
                            Text(String(format: "%.0f", settings.eqGains[idx]))
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundColor(.secondary)
                            Slider(
                                value: Binding(
                                    get: { Double(settings.eqGains[idx]) },
                                    set: { val in
                                        settings.eqGains[idx] = Float(val)
                                        settings.eqPresetId = "custom"
                                    }
                                ),
                                in: -12...12,
                                step: 0.5
                            )
                            .rotationEffect(.degrees(-90))
                            .frame(width: 90, height: 22)
                            .frame(width: 26, height: 96)
                            Text(formatFreq(kEqBandsHz[idx]))
                                .font(.system(size: 9))
                                .foregroundColor(.secondary)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }
        }
        .formStyle(.grouped)
    }

    private func navidromeTab(_ l: L10n) -> some View {
        Form {
            Section(l.navidrome) {
                TextField(l.serverURL, text: $settings.navidromeURL, prompt: Text("https://music.example.com"))
                TextField(l.username, text: $settings.navidromeUser)
                SecureField(l.password, text: $navidromePassword)
                    .onChange(of: navidromePassword) { newVal in
                        settings.setNavidromePassword(newVal)
                    }

                HStack {
                    Button(l.testConnection) {
                        isPinging = true
                        pingResult = nil
                        Task {
                            await appState.refreshNavidrome()
                            pingResult = appState.navidromeOnline
                            isPinging = false
                        }
                    }
                    .disabled(isPinging)

                    if isPinging {
                        ProgressView().controlSize(.small)
                    } else if let ok = pingResult {
                        Label(ok ? l.connected : l.disconnected, systemImage: ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .foregroundColor(ok ? ThemePalette.localGreen : ThemePalette.ytRed)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func privacyTab(_ l: L10n) -> some View {
        Form {
            Section(l.privacy) {
                Text(l.privacyNote)
                    .font(.caption)
                    .foregroundColor(.secondary)
                Toggle(l.enableYouTube, isOn: $settings.enableYouTube)
                Toggle(l.enableScrobbling, isOn: $settings.enableScrobbling)
                Toggle(l.enableOnlineBios, isOn: $settings.enableOnlineArtistInfo)
            }
        }
        .formStyle(.grouped)
    }

    private func aboutTab(_ l: L10n) -> some View {
        let accent = ThemePalette.accent(for: settings.theme)
        let version = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.1.1"
        let githubURL = URL(string: "https://github.com/lahavm/EKOLOCO")!

        return ScrollView {
            VStack(spacing: 18) {
                Spacer(minLength: 12)

                EKOLOCOMark(size: 88, showSquircle: true)
                    .shadow(color: .black.opacity(0.18), radius: 10, x: 0, y: 4)

                VStack(spacing: 5) {
                    Text("EKOLOCO")
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                        .tracking(1.0)

                    Text("Version \(version)")
                        .font(.system(size: 13, weight: .medium, design: .monospaced))
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3)
                        .background(accent.opacity(0.12), in: Capsule())
                }

                Text(settings.language == .hebrew
                     ? "נגן מוזיקה מאוחד עבור קבצים מקומיים, Navidrome ו-YouTube Music עם מנוע שמע Bit-Perfect."
                     : "Unified music player for Local Files, Navidrome, and YouTube Music with a bit-perfect audio engine.")
                    .font(.callout)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 420)

                VStack(spacing: 8) {
                    aboutRow(
                        icon: "waveform",
                        title: settings.language == .hebrew ? "מנוע שמע" : "Audio Engine",
                        value: "eko-core (Rust FFI)"
                    )
                    Divider().opacity(0.4)
                    aboutRow(
                        icon: "server.rack",
                        title: settings.language == .hebrew ? "מקורות נתמכים" : "Sources",
                        value: "Local · Navidrome · YouTube Music"
                    )
                    Divider().opacity(0.4)
                    aboutRow(
                        icon: "text.bubble",
                        title: settings.language == .hebrew ? "מילים" : "Lyrics",
                        value: "Local LRC · LRCLIB (Synced & Plain)"
                    )
                }
                .padding(14)
                .frame(maxWidth: 440)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.primary.opacity(0.05))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                )

                Link(destination: githubURL) {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.up.right.square")
                            .font(.system(size: 13, weight: .semibold))
                        Text("GitHub — lahavm/EKOLOCO")
                            .font(.subheadline.weight(.semibold))
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(accent.opacity(0.12), in: Capsule())
                }
                .buttonStyle(.plain)
                .foregroundColor(accent)

                Spacer(minLength: 8)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
        }
    }

    private func aboutRow(icon: String, title: String, value: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(ThemePalette.accent(for: settings.theme))
                .frame(width: 20)
            Text(title)
                .font(.subheadline)
                .foregroundColor(.secondary)
            Spacer()
            Text(value)
                .font(.subheadline.weight(.medium))
        }
    }

    private func chooseMusicFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            if !settings.localFolders.contains(url.path) {
                settings.localFolders.append(url.path)
            }
        }
    }

    private func formatFreq(_ hz: Int) -> String {
        hz >= 1000 ? "\(hz / 1000)k" : "\(hz)"
    }
}
