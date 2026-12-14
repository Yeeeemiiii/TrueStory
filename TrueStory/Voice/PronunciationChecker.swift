import Foundation

/// Compares what you meant to say with what the speech recognizer heard.
///
/// How it works: the iPad's speech recognizer knows standard German and English.
/// When it hears a different word than the one you read, or isn't sure, that's
/// usually a word you pronounced differently from the standard.
struct PronunciationResult {
    enum Verdict {
        /// Heard clearly as the right word.
        case clear
        /// Heard as the right word, but the recognizer wasn't sure.
        case unclear
        /// Heard as a different word.
        case different
        /// Not heard at all.
        case missed
    }

    struct Item: Identifiable {
        let id: Int
        var expected: String
        var verdict: Verdict
        /// What the recognizer heard instead (or the same word).
        var heard: TranscriptWord?
    }

    var items: [Item]

    var clearCount: Int { items.filter { $0.verdict == .clear }.count }
    var score: Double { items.isEmpty ? 0 : Double(clearCount) / Double(items.count) }
}

enum PronunciationChecker {
    static let practiceSentences: [AppLanguage: [String]] = [
        .german: [
            "Ich möchte gern ein Brötchen mit Käse.",
            "Die Straße ist heute Morgen sehr ruhig.",
            "Fischers Fritz fischt frische Fische.",
            "Eichhörnchen essen im Herbst gern Nüsse.",
            "Wir würden übermorgen zurückkommen.",
            "Der Bäcker verkauft zwölf Brezeln.",
        ],
        .english: [
            "The weather is rather nice this Thursday.",
            "She sells seashells by the seashore.",
            "I thought the world was round.",
            "Would you like a cup of water?",
            "Three thin thieves thought a thousand thoughts.",
            "The girl heard the bird early in the morning.",
        ],
        // Yoruba has no Apple voice: record each one once as your reference.
        .yoruba: [
            "Ẹ káàárọ̀.",
            "Ẹ ṣé.",
            "Báwo ni?",
            "Ó dàbọ̀.",
        ],
    ]

    /// Lowercase, no punctuation: so "Käse." and "käse" count as the same word.
    static func normalize(_ word: String) -> String {
        String(word.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(Character.init))
    }

    static func compare(expected text: String, heard: [TranscriptWord]) -> PronunciationResult {
        let expectedWords = WordDiff.words(in: text).filter { !normalize($0).isEmpty }
        let heardWords = heard.filter { !normalize($0.text).isEmpty }
        let expectedKeys = expectedWords.map(normalize)
        let heardKeys = heardWords.map { normalize($0.text) }

        var items: [PronunciationResult.Item] = []
        func addMatch(_ i: Int, _ j: Int) {
            let word = heardWords[j]
            items.append(.init(id: i, expected: expectedWords[i], verdict: word.isUnclear ? .unclear : .clear, heard: word))
        }

        var i = 0, j = 0
        for change in WordDiff.changes(from: expectedKeys, to: heardKeys) {
            while i < change.old.lowerBound { addMatch(i, j); i += 1; j += 1 }
            for (offset, index) in change.old.enumerated() {
                let heardIndex = change.new.lowerBound + offset
                if heardIndex < change.new.upperBound {
                    items.append(.init(id: index, expected: expectedWords[index], verdict: .different, heard: heardWords[heardIndex]))
                } else {
                    items.append(.init(id: index, expected: expectedWords[index], verdict: .missed, heard: nil))
                }
            }
            i = change.old.upperBound
            j = change.new.upperBound
        }
        while i < expectedWords.count && j < heardWords.count { addMatch(i, j); i += 1; j += 1 }
        while i < expectedWords.count {
            items.append(.init(id: i, expected: expectedWords[i], verdict: .missed, heard: nil))
            i += 1
        }
        return PronunciationResult(items: items)
    }
}
