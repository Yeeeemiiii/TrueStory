import Foundation

/// Keys for values stored in UserDefaults (edited on the Settings screen).
enum SettingsKeys {
    static let serverURL = "correction.serverURL"
    static let model = "correction.model"
    static let apiKey = "correction.apiKey"
    static let pencilOnly = "writing.pencilOnly"
    static let voiceLanguage = "voice.language"

    static let defaultServerURL = "http://mac-mini:11434"
    static let defaultModel = "llama3.2"
}

/// Languages TrueStory understands.
enum AppLanguage: String, CaseIterable, Identifiable, Codable {
    case auto
    case german = "de-DE"
    case english = "en-US"
    /// Apple can't recognize or speak Yoruba, so Yoruba uses your own recordings and typed text.
    case yoruba = "yo-NG"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .auto: return "Automatic"
        case .german: return "Deutsch"
        case .english: return "English"
        case .yoruba: return "Yorùbá"
        }
    }

    /// Languages a text or recording can be in (everything except "Automatic").
    static var spoken: [AppLanguage] { [.german, .english, .yoruba] }

    /// Whether Apple's speech recognition and voices support this language.
    var hasAppleSpeech: Bool { self == .german || self == .english }

    /// The language for a saved code like "de", "en-US", "yo-NG" or "mixed".
    static func from(code: String?) -> AppLanguage? {
        guard let code = code?.lowercased() else { return nil }
        if code.hasPrefix("de") { return .german }
        if code.hasPrefix("en") { return .english }
        if code.hasPrefix("yo") { return .yoruba }
        return nil
    }

    /// Guesses the language of a text on the iPad. Yoruba is spotted by its letters
    /// (ẹ ọ ṣ, tone marks), German and English by Apple's language detection.
    static func detect(in text: String) -> AppLanguage? {
        if looksYoruba(text) { return .yoruba }
        return from(code: HandwritingRecognizer.detectLanguage(text))
    }

    static func looksYoruba(_ text: String) -> Bool {
        let scalars = text.decomposedStringWithCanonicalMapping.unicodeScalars.map(\.value)
        // Dot below (ẹ ọ ṣ) is a clear sign. Tone marks count when there are a few of them.
        if scalars.contains(0x0323) { return true }
        let toneMarks = scalars.filter { $0 == 0x0300 || $0 == 0x0301 }.count
        return toneMarks >= 3
    }

    /// Human readable name for a short language code like "de" or "en".
    static func name(forCode code: String?) -> String {
        guard let code = code?.lowercased() else { return "Unknown" }
        if code.hasPrefix("de") { return "Deutsch" }
        if code.hasPrefix("en") { return "English" }
        if code.hasPrefix("yo") { return "Yorùbá" }
        if code == "mixed" { return "Deutsch + English" }
        return code
    }
}
