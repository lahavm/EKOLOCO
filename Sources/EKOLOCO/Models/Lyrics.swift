import Foundation

/// A single word-level timed segment inside a lyric line (matching apolo-cutefish `lyric_words.dart`).
public struct LyricWord: Codable, Hashable, Identifiable {
    public var id: String { "\(startMs)-\(endMs)-\(text)" }
    public let text: String
    public let startMs: Int
    public let endMs: Int

    public init(text: String, startMs: Int, endMs: Int) {
        self.text = text
        self.startMs = startMs
        self.endMs = endMs
    }

    /// Compact JSON tuple `[text, start, end]` matching `lyrics_store.dart`.
    public var asTuple: [Any] { [text, startMs, endMs] }
}

/// A single lyric line with optional word timings and duet right-alignment (`v2`).
public struct LyricLine: Codable, Hashable, Identifiable {
    public var id: String { "\(startMs)-\(endMs)-\(fullText)" }
    public let startMs: Int
    public let endMs: Int
    public let words: [LyricWord]
    /// True when the line belongs to a second vocalist (`agent == "v2"`).
    public let isRightAligned: Bool
    /// True when this line is an instrumental gap indicator.
    public let isInstrumental: Bool

    public init(
        startMs: Int,
        endMs: Int,
        words: [LyricWord],
        isRightAligned: Bool = false,
        isInstrumental: Bool = false
    ) {
        self.startMs = startMs
        self.endMs = endMs
        self.words = words
        self.isRightAligned = isRightAligned
        self.isInstrumental = isInstrumental
    }

    public var fullText: String {
        words.map(\.text).joined(separator: " ")
    }

    public var isHebrew: Bool {
        fullText.unicodeScalars.contains { (0x0590...0x05FF).contains($0.value) }
    }
}

/// Complete lyrics payload stored in the SHA-1 disk cache (`<cache>/letras/<sha1>.json`).
public struct CachedLyrics: Codable, Equatable {
    public let synced: Bool
    public let byWord: Bool
    public let source: String
    public let lines: [LyricLine]

    public init(synced: Bool, byWord: Bool, source: String, lines: [LyricLine]) {
        self.synced = synced
        self.byWord = byWord
        self.source = source
        self.lines = lines
    }
}

/// Raw word-part passed from lyrics providers (e.g. YouTube/LRCLIB/TTML).
public struct RawLyricPart: Hashable {
    public let text: String
    public let startMs: Int
    public let endMs: Int
    public let isBackground: Bool

    public init(text: String, startMs: Int, endMs: Int, isBackground: Bool = false) {
        self.text = text
        self.startMs = startMs
        self.endMs = endMs
        self.isBackground = isBackground
    }
}

/// Raw parsed lyric line before word-timing estimation.
public struct RawLyricLine: Hashable {
    public let text: String
    public let startMs: Int
    public let endMs: Int
    public let parts: [RawLyricPart]
    public let agent: String?

    public init(text: String, startMs: Int, endMs: Int, parts: [RawLyricPart] = [], agent: String? = nil) {
        self.text = text
        self.startMs = startMs
        self.endMs = endMs
        self.parts = parts
        self.agent = agent
    }
}
