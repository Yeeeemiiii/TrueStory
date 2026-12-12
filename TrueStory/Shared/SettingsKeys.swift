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

    var id: String { rawValue }

    var label: String {
        switch self {
        case .auto: return "Automatic"
        case .german: return "Deutsch"
        case .english: return "English"
        }
    }

    /// Human readable name for a short language code like "de" or "en".
    static func name(forCode code: String?) -> String {
        guard let code = code?.lowercased() else { return "Unknown" }
        if code.hasPrefix("de") { return "Deutsch" }
        if code.hasPrefix("en") { return "English" }
        if code == "mixed" { return "Deutsch + English" }
        return code
    }
}
