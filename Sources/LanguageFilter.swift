import Foundation
import NaturalLanguage

enum LanguageFilter {
    /// Clean, filter, and optionally truncate raw selected text according to configured source/target languages.
    /// Returns nil when the selection should be silently ignored (wrong language, noise, URL, pure symbols, etc.).
    static func prepare(
        rawText: String,
        sourceMode: SourceLanguageMode,
        targetLanguage: TargetLanguageOption,
        maxCharacters: Int = 1200
    ) -> PreparedSelection? {
        // Normalize whitespace without destroying intentional paragraphs
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return nil }

        // If source == target, skip silently
        if sourceMode.localeIdentifier == targetLanguage.localeIdentifier {
            return nil
        }

        // Ignore obvious non-translatable noise (URLs, file paths, pure numbers/symbols)
        if isNonTranslatableNoise(trimmed) {
            return nil
        }

        // Enforce language match
        guard matchesSourceLanguage(trimmed, mode: sourceMode) else {
            return nil
        }

        // Truncate overly long selections cleanly at word/sentence boundary
        let originalCount = trimmed.count
        if originalCount > maxCharacters {
            let cut = truncateCleanly(trimmed, limit: maxCharacters)
            return PreparedSelection(text: cut, wasTruncated: true, originalCharCount: originalCount)
        }

        return PreparedSelection(text: trimmed, wasTruncated: false, originalCharCount: originalCount)
    }

    private static func isNonTranslatableNoise(_ text: String) -> Bool {
        let lower = text.lowercased()
        // Pure single URL or email
        if !text.contains(" ") && !text.contains("\n") {
            if lower.hasPrefix("http://") || lower.hasPrefix("https://") || lower.hasPrefix("www.") || lower.hasPrefix("file://") {
                return true
            }
            if lower.hasPrefix("/") && text.contains("/") && text.filter({ $0 == "/" }).count >= 2 {
                return true
            }
            if lower.hasPrefix("0x") && text.dropFirst(2).allSatisfy({ $0.isHexDigit }) {
                return true
            }
        }

        // Must contain at least some letters (not pure numbers, punctuation, whitespace)
        let letters = text.unicodeScalars.filter { CharacterSet.letters.contains($0) }
        if letters.count < 2 {
            return true
        }

        return false
    }

    private static func matchesSourceLanguage(_ text: String, mode: SourceLanguageMode) -> Bool {
        let scalars = Array(text.unicodeScalars)
        let nonWhitespaceCount = max(1, scalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) }.count)
        let asciiLetterCount = scalars.filter { ($0.value >= 65 && $0.value <= 90) || ($0.value >= 97 && $0.value <= 122) }.count
        let cjkCount = scalars.filter { isCJKScalar($0) }.count
        let kanaCount = scalars.filter { isJapaneseKana($0) }.count

        let cjkRatio = Double(cjkCount) / Double(nonWhitespaceCount)
        let asciiLetterRatio = Double(asciiLetterCount) / Double(nonWhitespaceCount)

        switch mode {
        case .englishOnly:
            // Must contain at least one English word of length >= 2
            guard hasEnglishWord(text) else { return false }
            // Reject Chinese/Japanese-dominant selections (allow small mixed quotes/code comments)
            if kanaCount > 0 || cjkRatio > 0.20 {
                return false
            }

            // For short selections (single words, technical terms, short VS Code error phrases),
            // NLLanguageRecognizer can be uncertain; ASCII English heuristics are far more reliable.
            if text.count <= 45 {
                return asciiLetterRatio >= 0.40
            }

            // For medium/long text, combine NLLanguageRecognizer with ASCII ratio
            let recognizer = NLLanguageRecognizer()
            recognizer.processString(text)
            if let dominant = recognizer.dominantLanguage {
                if dominant == .english {
                    return true
                }
                // Check English hypothesis confidence (handles code-mixed English docs/stacktraces)
                let hypotheses = recognizer.languageHypotheses(withMaximum: 3)
                if let enProb = hypotheses[.english], enProb >= 0.25, asciiLetterRatio >= 0.50 {
                    return true
                }
                // Reject clear non-English Latin languages (French/German/Spanish) unless mostly English technical text
                let nonEnLatin: Set<NLLanguage> = [.french, .german, .spanish, .italian, .portuguese, .dutch, .turkish, .vietnamese, .indonesian]
                if nonEnLatin.contains(dominant), let topProb = hypotheses[dominant], topProb > 0.70 {
                    return false
                }
            }

            return asciiLetterRatio >= 0.55

        case .japaneseOnly:
            if kanaCount >= 2 { return true }
            let recognizer = NLLanguageRecognizer()
            recognizer.processString(text)
            return recognizer.dominantLanguage == .japanese

        case .chineseOnly:
            if cjkCount >= 2 && kanaCount == 0 && cjkRatio >= 0.30 {
                return true
            }
            let recognizer = NLLanguageRecognizer()
            recognizer.processString(text)
            return recognizer.dominantLanguage == .simplifiedChinese || recognizer.dominantLanguage == .traditionalChinese
        }
    }

    private static func hasEnglishWord(_ text: String) -> Bool {
        var streak = 0
        for scalar in text.unicodeScalars {
            if (scalar.value >= 65 && scalar.value <= 90) || (scalar.value >= 97 && scalar.value <= 122) {
                streak += 1
                if streak >= 2 { return true }
            } else {
                streak = 0
            }
        }
        return false
    }

    private static func isCJKScalar(_ scalar: UnicodeScalar) -> Bool {
        let v = scalar.value
        return (0x4E00...0x9FFF).contains(v)
            || (0x3400...0x4DBF).contains(v)
            || (0xF900...0xFAFF).contains(v)
    }

    private static func isJapaneseKana(_ scalar: UnicodeScalar) -> Bool {
        let v = scalar.value
        return (0x3040...0x309F).contains(v) || (0x30A0...0x30FF).contains(v)
    }

    private static func truncateCleanly(_ text: String, limit: Int) -> String {
        let endIdx = text.index(text.startIndex, offsetBy: limit)
        let prefix = String(text[..<endIdx])
        if let lastSpace = prefix.lastIndex(where: { $0 == " " || $0 == "\n" }),
           prefix.distance(from: lastSpace, to: prefix.endIndex) <= 30 {
            return String(prefix[..<lastSpace]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return prefix.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
