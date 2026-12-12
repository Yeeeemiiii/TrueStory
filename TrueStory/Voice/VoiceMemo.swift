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

    var transcript: String { words.map(\.text).joined(separator: " ") }
}
