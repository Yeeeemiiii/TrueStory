import Foundation

/// One spoken word with the moment it was said, so you can tap it to hear yourself.
struct TranscriptWord: Codable, Equatable {
    var text: String
    var start: TimeInterval
    var duration: TimeInterval
    /// 0...1, how sure the speech recognizer was. 0 can also mean "not reported".
    var confidence: Float

    var end: TimeInterval { start + duration }
    /// Words the recognizer struggled with. Often a sign of an unusual pronunciation.
    var isUnclear: Bool { confidence > 0 && confidence < 0.5 }
}

enum TranscriptionStatus: String, Codable {
    case notStarted, transcribing, done, failed
    /// Yoruba: you type the text yourself, because Apple can't transcribe it.
    case typed
}

struct VoiceMemo: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var createdAt = Date()
    var duration: TimeInterval = 0
    /// "de-DE" or "en-US", once transcribed.
    var localeID: String?
    var words: [TranscriptWord] = []
    var status: TranscriptionStatus = .notStarted
    var errorMessage: String?
    /// Text you typed yourself (used for Yoruba memos).
    var typedText: String?

    var transcript: String { words.map(\.text).joined(separator: " ") }

    var language: AppLanguage? { AppLanguage.from(code: localeID) }
    var isYoruba: Bool { language == .yoruba }

    /// The memo's text: the automatic transcript, or what you typed.
    var text: String {
        if !words.isEmpty { return transcript }
        return typedText ?? ""
    }
}
