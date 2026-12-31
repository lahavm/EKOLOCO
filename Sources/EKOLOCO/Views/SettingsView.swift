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
