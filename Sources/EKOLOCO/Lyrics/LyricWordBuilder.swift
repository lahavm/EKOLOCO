import Foundation

/// Port of `apolo-cutefish`'s `lyric_words.dart`.
/// Uses provider word-level timings when available (`parts` with `!isBackground`),
/// otherwise estimates word timings weighted by vowel-group syllable count and punctuation pauses.
public enum LyricWordBuilder {
    public static func buildLines(from rawLines: [RawLyricLine]) -> (lines: [LyricLine], byWord: Bool) {
        var hasRealWords = false
        var out: [LyricLine] = []

        for raw in rawLines {
            let isRight = raw.agent == "v2"
            let trimmed = raw.text.trimmingCharacters(in: .whitespacesAndNewlines)

            if trimmed.isEmpty && raw.parts.isEmpty {
                out.append(LyricLine(
                    startMs: raw.startMs,
                    endMs: raw.endMs,
                    words: [],
                    isRightAligned: isRight,
                    isInstrumental: true
                ))
                continue
            }

            let foregroundParts = raw.parts.filter { !$0.isBackground && !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }
            if !foregroundParts.isEmpty {
                hasRealWords = true
                let words = foregroundParts.map {
                    LyricWord(text: $0.text.trimmingCharacters(in: .whitespaces), startMs: $0.startMs, endMs: max($0.startMs + 40, $0.endMs))
                }
                out.append(LyricLine(startMs: raw.startMs, endMs: raw.endMs, words: words, isRightAligned: isRight))
            } else {
                let estimated = estimateWords(text: trimmed, startMs: raw.startMs, endMs: raw.endMs)
                out.append(LyricLine(startMs: raw.startMs, endMs: raw.endMs, words: estimated, isRightAligned: isRight))
            }
        }

        return (out, hasRealWords)
    }

    /// Estimates per-word timings using vowel-group syllables + punctuation pauses
    /// (`[,;:]` = 0.6, `[.!?…]` = 0.9), with reveal window `min(lineDur * 0.9, totalWeight * 220 + 250)`.
    public static func estimateWords(text: String, startMs: Int, endMs: Int) -> [LyricWord] {
        let tokens = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard !tokens.isEmpty else { return [] }

        let lineDur = max(400, endMs - startMs)
        let weights = tokens.map { wordWeight($0) }
        let totalWeight = max(0.5, weights.reduce(0, +))
        let revealWindow = min(Double(lineDur) * 0.9, totalWeight * 220.0 + 250.0)

        var cursor = Double(startMs)
        var words: [LyricWord] = []
        words.reserveCapacity(tokens.count)

        for (i, token) in tokens.enumerated() {
            let slice = revealWindow * (weights[i] / totalWeight)
            let wStart = Int(cursor.rounded())
            let wEnd = max(wStart + 40, Int((cursor + slice).rounded()))
            words.append(LyricWord(text: token, startMs: wStart, endMs: wEnd))
            cursor += slice
        }
        return words
    }

    private static func wordWeight(_ word: String) -> Double {
        var syllables = max(1, countSyllables(word))
        // Keep Hebrew words (which often omit niqqud vowels) proportional by character length
        if word.unicodeScalars.contains(where: { (0x0590...0x05FF).contains($0.value) }) {
            syllables = max(1, (word.count + 1) / 2)
        }

        var weight = Double(syllables)
        if let last = word.last {
            if ",;:".contains(last) {
                weight += 0.6
            } else if ".!?…".contains(last) {
                weight += 0.9
            }
        }
        return weight
    }

    private static func countSyllables(_ word: String) -> Int {
        let vowels: Set<Character> = ["a", "e", "i", "o", "u", "y", "A", "E", "I", "O", "U", "Y"]
        var count = 0
        var prevVowel = false
        for ch in word {
            let isV = vowels.contains(ch)
            if isV && !prevVowel {
                count += 1
            }
            prevVowel = isV
        }
        return max(1, count)
    }
}
