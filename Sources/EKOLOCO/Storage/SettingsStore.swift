import Foundation
import SwiftUI

/// Sidebar navigation destinations (draggable & hideable per user request).
public enum SidebarTab: String, Codable, CaseIterable, Identifiable {
    case home
    case albums
    case artists
    case tracks
    case navidrome
    case localFiles
    case youtube
    case favorites
    case playlists
    case nowPlaying
    case lyrics

    public var id: String { rawValue }

    public var systemImage: String {
        switch self {
        case .home: return "house.fill"
        case .albums: return "square.grid.2x2.fill"
        case .artists: return "music.mic"
        case .tracks: return "music.note.list"
        case .localFiles: return "folder.fill"
        case .navidrome: return "server.rack"
        case .youtube: return "play.rectangle.fill"
        case .favorites: return "heart.fill"
        case .playlists: return "list.bullet.rectangle.fill"
        case .nowPlaying: return "waveform"
        case .lyrics: return "quote.bubble.fill"
        }
    }

    public func title(_ l: L10n) -> String {
        switch self {
        case .home: return l.home
        case .albums: return l.albums
        case .artists: return l.artists
        case .tracks: return l.tracks
        case .localFiles: return l.localFiles
        case .navidrome: return l.navidrome
        case .youtube: return l.youtube
        case .favorites: return l.favorites
        case .playlists: return l.playlists
        case .nowPlaying: return l.nowPlaying
        case .lyrics: return l.lyrics
        }
    }
}

/// Multi-theme switcher options (Feature #9).
public enum AppTheme: String, Codable, CaseIterable, Identifiable {
    case appleMusic
    case eco
    case violet
    case catppuccin

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .appleMusic: return "Apple Music"
        case .eco: return "Eco"
        case .violet: return "Violet"
        case .catppuccin: return "Catppuccin"
        }
    }
}

/// 10-band EQ frequencies matching `eko-core::eq_presets::EQ_BANDS`.
public let kEqBandsHz: [Int] = [60, 170, 310, 600, 1000, 3000, 6000, 12000, 14000, 16000]

public struct EqPreset: Identifiable, Hashable {
    public let id: String
    public let name: String
    public let gains: [Float]

    public static let all: [EqPreset] = [
        EqPreset(id: "flat", name: "Flat (Bit-Perfect)", gains: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
        EqPreset(id: "bass", name: "Bass Boost", gains: [6, 5, 3, 1, 0, 0, 0, 0, 0, 0]),
        EqPreset(id: "vocal", name: "Vocal Presence", gains: [-2, -1, 0, 2, 4, 4, 2, 0, -1, -2]),
        EqPreset(id: "acoustic", name: "Acoustic", gains: [4, 3, 1, 1, 2, 2, 3, 3, 3, 2]),
        EqPreset(id: "electronic", name: "Electronic", gains: [5, 4, 1, 0, -1, 1, 2, 4, 5, 5]),
        EqPreset(id: "rock", name: "Rock", gains: [5, 4, 2, -1, -1, 1, 3, 4, 5, 5]),
        EqPreset(id: "jazz", name: "Jazz", gains: [3, 2, 1, 2, -1, -1, 0, 2, 3, 4]),
        EqPreset(id: "classical", name: "Classical", gains: [4, 3, 2, 1, -1, -1, 0, 2, 3, 4]),
        EqPreset(id: "lateNight", name: "Late Night", gains: [-4, -3, -1, 1, 2, 2, 0, -2, -3, -4])
    ]
}

public enum ReplayGainSetting: String, Codable, CaseIterable, Identifiable {
    case off
    case track
    case album

    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .off: return "Off"
        case .track: return "Track"
        case .album: return "Album"
        }
    }
}

/// Download quality setting for Navidrome & YouTube offline downloads.
public enum DownloadQuality: String, Codable, CaseIterable, Identifiable {
    case original
    case high
    case medium
    case low

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .original: return "Original (Lossless)"
        case .high: return "High (320 kbps)"
        case .medium: return "Medium (192 kbps)"
        case .low: return "Low (128 kbps)"
        }
    }

    public var maxBitRateKbps: Int? {
        switch self {
        case .original: return nil
        case .high: return 320
        case .medium: return 192
        case .low: return 128
        }
    }

    public var preferredYouTubeItags: [Int] {
        switch self {
        case .original, .high: return [141, 140, 139]
        case .medium: return [140, 139]
        case .low: return [139, 140]
        }
    }
}

public enum YouTubeDownloadQuality: String, Codable, CaseIterable, Identifiable {
    case best
    case standard
    case dataSaver

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .best: return "Best (256 kbps AAC)"
        case .standard: return "Standard (128 kbps AAC)"
        case .dataSaver: return "Data Saver (48 kbps HE-AAC)"
        }
    }

    public var preferredItags: [Int] {
        switch self {
        case .best: return [141, 140, 139]
        case .standard: return [140, 139]
        case .dataSaver: return [139, 140]
        }
    }
}

/// Persistent app settings backed by JSON in `~/Library/Application Support/EKOLOCO/settings.json`.
public final class SettingsStore: ObservableObject {
    @Published public var language: AppLanguage { didSet { save() } }
    @Published public var theme: AppTheme { didSet { save() } }

    // Privacy toggles (opt-in, default false)
    @Published public var enableYouTube: Bool { didSet { save() } }
    @Published public var enableScrobbling: Bool { didSet { save() } }
    @Published public var enableOnlineArtistInfo: Bool { didSet { save() } }

    // Audio & EQ
    @Published public var outputDevice: String { didSet { save() } }
    @Published public var volume: Double { didSet { save() } }
    @Published public var eqEnabled: Bool { didSet { save() } }
    @Published public var eqPreamp: Double { didSet { save() } }
    @Published public var eqGains: [Float] { didSet { save() } }
    @Published public var eqPresetId: String { didSet { save() } }
    @Published public var replayGainMode: ReplayGainSetting { didSet { save() } }
    @Published public var navidromeDownloadQuality: DownloadQuality { didSet { save() } }
    @Published public var youtubeDownloadQuality: YouTubeDownloadQuality { didSet { save() } }
    @Published public var autoSkipUnavailable: Bool { didSet { save() } }

    // Navidrome
    @Published public var navidromeURL: String { didSet { save() } }
    @Published public var navidromeUser: String { didSet { save() } }

    // Local Library
    @Published public var localFolders: [String] { didSet { save() } }

    // Sidebar customization
    @Published public var sidebarOrder: [SidebarTab] { didSet { save() } }
    @Published public var hiddenTabs: Set<SidebarTab> { didSet { save() } }

    // YouTube history
    @Published public var recentYouTubeSearches: [String] { didSet { save() } }

    public var l10n: L10n { L10n(language) }

    public var downloadsDirectory: URL {
        let music = FileManager.default.urls(for: .musicDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Music")
        let dir = music.appendingPathComponent("EKOLOCO/YouTube Downloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private struct Snapshot: Codable {
        var language: AppLanguage = .english
        var theme: AppTheme = .appleMusic
        var enableYouTube: Bool = true
        var enableScrobbling: Bool = false
        var enableOnlineArtistInfo: Bool = true
        var outputDevice: String = ""
        var volume: Double = 1.0
        var eqEnabled: Bool = false
        var eqPreamp: Double = 0.0
        var eqGains: [Float] = Array(repeating: 0, count: 10)
        var eqPresetId: String = "flat"
        var replayGainMode: ReplayGainSetting = .off
        var navidromeDownloadQuality: DownloadQuality = .original
        var youtubeDownloadQuality: YouTubeDownloadQuality = .best
        var autoSkipUnavailable: Bool = true
        var navidromeURL: String = ""
        var navidromeUser: String = ""
        var localFolders: [String] = []
        var sidebarOrder: [SidebarTab] = SidebarTab.allCases
        var hiddenTabs: [SidebarTab] = []
        var recentYouTubeSearches: [String] = []
    }

    private var fileURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("EKOLOCO", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("settings.json")
    }

    private var isBooting = true

    public init() {
        let snap: Snapshot
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("EKOLOCO/settings.json")
        if let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode(Snapshot.self, from: data) {
            snap = decoded
        } else {
            snap = Snapshot()
        }

        self.language = snap.language
        self.theme = snap.theme
        self.enableYouTube = snap.enableYouTube
        self.enableScrobbling = snap.enableScrobbling
        self.enableOnlineArtistInfo = snap.enableOnlineArtistInfo
        self.outputDevice = snap.outputDevice
        self.volume = snap.volume
        self.eqEnabled = snap.eqEnabled
        self.eqPreamp = snap.eqPreamp
        self.eqGains = snap.eqGains.count == 10 ? snap.eqGains : Array(repeating: 0, count: 10)
        self.eqPresetId = snap.eqPresetId
        self.replayGainMode = snap.replayGainMode
        self.navidromeDownloadQuality = snap.navidromeDownloadQuality
        self.youtubeDownloadQuality = snap.youtubeDownloadQuality
        self.autoSkipUnavailable = snap.autoSkipUnavailable
        self.navidromeURL = snap.navidromeURL
        self.navidromeUser = snap.navidromeUser
        self.localFolders = snap.localFolders

        // Preserve saved tab order while placing newly introduced Navidrome beside other sources.
        var order = snap.sidebarOrder
        for tab in SidebarTab.allCases where !order.contains(tab) {
            if tab == .navidrome, let localFilesIndex = order.firstIndex(of: .localFiles) {
                order.insert(tab, at: localFilesIndex)
            } else {
                order.append(tab)
            }
        }
        self.sidebarOrder = order
        self.hiddenTabs = Set(snap.hiddenTabs)
        self.recentYouTubeSearches = snap.recentYouTubeSearches
        self.isBooting = false
    }

    public func navidromePassword() -> String {
        KeychainHelper.load(key: "navidrome_password") ?? ""
    }

    public func setNavidromePassword(_ pwd: String) {
        if pwd.isEmpty {
            KeychainHelper.delete(key: "navidrome_password")
        } else {
            KeychainHelper.save(key: "navidrome_password", value: pwd)
        }
    }

    public func applyEqPreset(_ preset: EqPreset) {
        eqPresetId = preset.id
        eqGains = preset.gains
        if preset.id == "flat" {
            eqPreamp = 0
            eqEnabled = false
        } else {
            eqEnabled = true
        }
    }

    public func addRecentSearch(_ query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        recentYouTubeSearches.removeAll { $0.caseInsensitiveCompare(trimmed) == .orderedSame }
        recentYouTubeSearches.insert(trimmed, at: 0)
        if recentYouTubeSearches.count > 12 {
            recentYouTubeSearches = Array(recentYouTubeSearches.prefix(12))
        }
    }

    public func hideTab(_ tab: SidebarTab) {
        // Never allow hiding all tabs
        guard sidebarOrder.count - hiddenTabs.count > 1 else { return }
        hiddenTabs.insert(tab)
    }

    public func restoreAllTabs() {
        hiddenTabs.removeAll()
    }

    public func resetSidebar() {
        sidebarOrder = SidebarTab.allCases
        hiddenTabs.removeAll()
    }

    public func moveTab(from source: IndexSet, to destination: Int) {
        sidebarOrder.move(fromOffsets: source, toOffset: destination)
    }

    private func save() {
        guard !isBooting else { return }
        let snap = Snapshot(
            language: language,
            theme: theme,
            enableYouTube: enableYouTube,
            enableScrobbling: enableScrobbling,
            enableOnlineArtistInfo: enableOnlineArtistInfo,
            outputDevice: outputDevice,
            volume: volume,
            eqEnabled: eqEnabled,
            eqPreamp: eqPreamp,
            eqGains: eqGains,
            eqPresetId: eqPresetId,
            replayGainMode: replayGainMode,
            navidromeDownloadQuality: navidromeDownloadQuality,
            youtubeDownloadQuality: youtubeDownloadQuality,
            autoSkipUnavailable: autoSkipUnavailable,
            navidromeURL: navidromeURL,
            navidromeUser: navidromeUser,
            localFolders: localFolders,
            sidebarOrder: sidebarOrder,
            hiddenTabs: Array(hiddenTabs),
            recentYouTubeSearches: recentYouTubeSearches
        )
        if let data = try? JSONEncoder().encode(snap) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}
