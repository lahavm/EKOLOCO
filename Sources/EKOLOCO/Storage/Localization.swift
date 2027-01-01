import SwiftUI

/// Supported UI languages with automatic RTL layout direction for Hebrew.
public enum AppLanguage: String, CaseIterable, Identifiable, Codable {
    case english = "en"
    case hebrew = "he"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .english: return "English"
        case .hebrew: return "עברית"
        }
    }

    public var layoutDirection: LayoutDirection {
        self == .hebrew ? .rightToLeft : .leftToRight
    }
}

/// Complete localized string table for English and Hebrew UI.
public struct L10n {
    public let lang: AppLanguage

    public init(_ lang: AppLanguage) {
        self.lang = lang
    }

    private func t(_ en: String, _ he: String) -> String {
        lang == .hebrew ? he : en
    }

    // Navigation / Sidebar
    public var home: String { t("Home", "בית") }
    public var albums: String { t("Albums", "אלבומים") }
    public var artists: String { t("Artists", "אמנים") }
    public var tracks: String { t("Tracks", "שירים") }
    public var localFiles: String { t("Local Files", "קבצים מקומיים") }
    public var youtube: String { t("YouTube Music", "YouTube Music") }
    public var playlists: String { t("Playlists", "פלייליסטים") }
    public var nowPlaying: String { t("Now Playing", "מתנגן עכשיו") }
    public var lyrics: String { t("Lyrics", "מילים") }
    public var queue: String { t("Queue", "תור השמעה") }
    public var settings: String { t("Settings", "הגדרות") }
    public var searchPlaceholder: String { t("Search tracks, artists, albums...", "חיפוש שירים, אמנים, אלבומים...") }
    public var hideTab: String { t("Hide Tab", "הסתר לשונית") }
    public var restoreTabs: String { t("Restore Hidden Tabs", "שחזר לשוניות מוסתרות") }
    public var resetSidebar: String { t("Reset Sidebar", "אפס סרגל צד") }

    // Home
    public var recentlyPlayed: String { t("Recently Played", "נוגן לאחרונה") }
    public var suggestedForYou: String { t("Suggested For You", "מומלץ עבורך") }
    public var downloadedSongs: String { t("Saved Offline", "שמור לאופליין") }
    public var navidromeOfflineBanner: String {
        t("Navidrome is unavailable — showing local files and YouTube suggestions.",
          "Navidrome לא זמין — מציג קבצים מקומיים והמלצות מ-YouTube.")
    }

    // Badges & Sources
    public var allSources: String { t("All", "הכל") }
    public var saved: String { t("Saved", "שמור") }
    public var downloadFromYT: String { t("Download from YouTube", "הורד מ-YouTube") }
    public var downloading: String { t("Downloading...", "מוריד...") }
    public var removeDownload: String { t("Remove Download", "מחק הורדה") }
    public var addToPlaylist: String { t("Add to Playlist", "הוסף לפלייליסט") }
    public var playNext: String { t("Play Next", "נגן הבא") }
    public var addToQueue: String { t("Add to Queue", "הוסף לתור") }
    public var createStation: String { t("Create Station", "צור תחנה") }
    public var newPlaylist: String { t("New Playlist", "פלייליסט חדש") }
    public var deletePlaylist: String { t("Delete Playlist", "מחק פלייליסט") }
    public var renamePlaylist: String { t("Rename Playlist", "שנה שם פלייליסט") }
    public var removeFromPlaylist: String { t("Remove from Playlist", "הסר מהפלייליסט") }
    public var playlistName: String { t("Playlist Name", "שם הפלייליסט") }
    public var rename: String { t("Rename", "שנה שם") }
    public var sortBy: String { t("Sort", "מיון") }
    public var year: String { t("Year", "שנה") }
    public var noArtists: String { t("No artists found.", "לא נמצאו אמנים.") }
    public var playAll: String { t("Play All", "נגן הכל") }
    public var shuffle: String { t("Shuffle", "ערבוב") }

    // Table Columns
    public var title: String { t("Title", "שם") }
    public var artist: String { t("Artist", "אמן") }
    public var album: String { t("Album", "אלבום") }
    public var source: String { t("Source", "מקור") }
    public var duration: String { t("Time", "זמן") }

    // Bit-perfect / Signal Path
    public var bitPerfect: String { t("BIT-PERFECT", "BIT-PERFECT") }
    public var notBitPerfect: String { t("NOT BIT-PERFECT", "לא BIT-PERFECT") }
    public var signalPath: String { t("Signal Path", "נתיב שמע") }
    public var sourceNode: String { t("Source", "מקור") }
    public var processingNode: String { t("Processing", "עיבוד") }
    public var outputNode: String { t("Output", "פלט") }
    public var lossyWarning: String {
        t("Lossy stream: source audio is compressed (e.g. YouTube AAC/MP3).",
          "זרם דחוס (Lossy): השמע מהמקור דחוס (למשל YouTube AAC/MP3).")
    }
    public var eqWarning: String {
        t("Equalizer is active and modifies audio samples.",
          "האקולייזר פעיל ומשנה את דגימות השמע.")
    }
    public var volumeWarning: String {
        t("Software volume is below 100% (attenuating samples).",
          "עוצמת התוכנה מתחת ל-100% (הנחתת דגימות).")
    }
    public var replayGainWarning: String {
        t("ReplayGain adjustment is active.",
          "התאמת ReplayGain פעילה.")
    }
    public var resampleWarning: String {
        t("Sample rate mismatch: audio is being resampled.",
          "אי-התאמת קצב דגימה: השמע עובר דגימה מחדש (Resampling).")
    }
    public var osResampleWarning: String {
        t("OS output device sample rate differs from stream rate.",
          "קצב הדגימה של התקן הפלט שונה מקצב הזרם.")
    }
    public var untouchedPath: String {
        t("Samples pass directly from decoder to DAC with zero modification.",
          "הדגימות עוברות ישירות מהמפענח ל-DAC ללא שום שינוי.")
    }

    // Lyrics
    public var noLyrics: String { t("No lyrics found for this track.", "לא נמצאו מילים לשיר זה.") }
    public var loadingLyrics: String { t("Loading lyrics...", "טוען מילים...") }
    public var syncedWordByWord: String { t("Word-by-word synced", "מסונכרן מילה-במילה") }
    public var syncedLines: String { t("Line synced", "מסונכרן שורות") }
    public var unsyncedLyrics: String { t("Unsynced lyrics", "מילים ללא סנכרון") }
    public var instrumental: String { t("Instrumental", "אינסטרומנטלי") }

    // YouTube
    public var ytSearchPlaceholder: String { t("Search YouTube Music...", "חיפוש ב-YouTube Music...") }
    public var ytDisabledNotice: String {
        t("YouTube Music is disabled for privacy. Enable it in Settings → Privacy.",
          "YouTube Music כבוי לשמירה על פרטיות. ניתן להפעיל בהגדרות ← פרטיות.")
    }
    public var recentSearches: String { t("Recent Searches", "חיפושים אחרונים") }
    public var favorites: String { t("Favorites", "מועדפים") }
    public var openSettings: String { t("Open Settings", "פתח הגדרות") }

    // Settings
    public var general: String { t("General", "כללי") }
    public var audioAndEQ: String { t("Audio & EQ", "שמע ואקולייזר") }
    public var navidrome: String { t("Navidrome", "Navidrome") }
    public var privacy: String { t("Privacy", "פרטיות") }
    public var about: String { t("About", "אודות") }
    public var appearance: String { t("Appearance", "מראה") }
    public var language: String { t("Language", "שפה") }
    public var theme: String { t("Theme", "ערכת נושא") }
    public var outputDevice: String { t("Output Device", "התקן פלט") }
    public var systemDefault: String { t("System Default", "ברירת מחדל של המערכת") }
    public var equalizer: String { t("10-Band Equalizer", "אקולייזר 10 ערוצים") }
    public var eqEnabled: String { t("Enable EQ", "הפעל אקולייזר") }
    public var preamp: String { t("Preamp", "קדם-מגבר") }
    public var preset: String { t("Preset", "הגדרה מוכנה") }
    public var flatReset: String { t("Flat (Bit-Perfect)", "שטוח (Bit-Perfect)") }
    public var musicFolders: String { t("Local Music Folders", "תיקיות מוזיקה מקומיות") }
    public var addFolder: String { t("Add Folder", "הוסף תיקייה") }
    public var rescan: String { t("Rescan Library", "סרוק ספרייה מחדש") }
    public var serverURL: String { t("Server URL", "כתובת שרת") }
    public var username: String { t("Username", "שם משתמש") }
    public var password: String { t("Password", "סיסמה") }
    public var testConnection: String { t("Test Connection", "בדוק חיבור") }
    public var connected: String { t("Connected", "מחובר") }
    public var disconnected: String { t("Disconnected", "מנותק") }
    public var enableYouTube: String { t("Enable YouTube Music (Innertube)", "הפעל YouTube Music (Innertube)") }
    public var enableScrobbling: String { t("Enable Scrobbling (Now Playing)", "הפעל Scrobbling") }
    public var enableOnlineBios: String { t("Enable Online Artist Info & Lyrics", "הפעל מידע על אמנים ומילים מהרשת") }
    public var privacyNote: String {
        t("All network lookups beyond your Navidrome server are opt-in and off by default.",
          "כל פנייה לרשת מחוץ לשרת Navidrome היא בהסכמה מראש וכבויה כברירת מחדל.")
    }
    public var autoSkipUnavailable: String {
        t("Auto-skip unavailable tracks", "דלג אוטומטית על שירים לא זמינים")
    }
    public var replayGainMode: String { t("ReplayGain", "ReplayGain") }
    public var downloadsFolder: String { t("YouTube Downloads Folder", "תיקיית הורדות YouTube") }
    public var openFolder: String { t("Reveal in Finder", "הצג ב-Finder") }
    public var clearQueue: String { t("Clear Queue", "נקה תור") }
    public var emptyQueue: String { t("Queue is empty.", "תור ההשמעה ריק.") }
    public var noLocalTracks: String { t("No local tracks yet. Add a folder in Settings.", "אין עדיין שירים מקומיים. הוסף תיקייה בהגדרות.") }
    public var noPlaylists: String { t("No playlists yet. Create one to mix Local, Navidrome, and YouTube tracks.", "אין פלייליסטים עדיין. צור אחד כדי לשלב שירים מקומיים, Navidrome ו-YouTube.") }
    public var done: String { t("Done", "סיום") }
    public var close: String { t("Close", "סגור") }
    public var librarySection: String { t("Library", "ספרייה") }
    public var sourcesSection: String { t("Sources", "מקורות") }
    public var collectionsSection: String { t("Collections", "אוספים") }
    public var playlistsSection: String { t("Playlists", "פלייליסטים") }
}
