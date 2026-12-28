import Foundation

/// A recording of you (or someone you trust) saying a Yoruba word or sentence the right way.
/// Apple has no Yoruba voice, so these recordings are what "Hear it said" plays.
struct ReferenceRecording: Codable, Identifiable, Equatable {
    var id = UUID()
    var text: String
    var createdAt = Date()
}

/// Saves reference recordings in Documents/Yoruba References.
@MainActor
final class YorubaReferenceStore: ObservableObject {
    @Published private(set) var recordings: [ReferenceRecording] = []

    private let directory = Storage.directory("Yoruba References")
    private var indexURL: URL { directory.appendingPathComponent("references.json") }

    init() {
        recordings = Storage.read([ReferenceRecording].self, from: indexURL) ?? []
    }

    /// Matches texts regardless of capitals, punctuation or how the accents were typed.
    static func key(for text: String) -> String {
        let composed = text.precomposedStringWithCanonicalMapping.lowercased()
        let kept = composed.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : " " }
        return String(kept).split(separator: " ").joined(separator: " ")
    }

    func recording(for text: String) -> ReferenceRecording? {
        let key = Self.key(for: text)
        guard !key.isEmpty else { return nil }
        return recordings.first { Self.key(for: $0.text) == key }
    }

    func audioURL(for recording: ReferenceRecording) -> URL {
        directory.appendingPathComponent("\(recording.id.uuidString).m4a")
    }

    /// Where to record a new reference before it's saved.
    var draftURL: URL { directory.appendingPathComponent("draft.m4a") }

    /// Keeps the draft recording as the reference for this text, replacing any older one.
    @discardableResult
    func saveDraft(for text: String) -> ReferenceRecording? {
        if let old = recording(for: text) { delete(old) }
        let recording = ReferenceRecording(text: text)
        do {
            try FileManager.default.moveItem(at: draftURL, to: audioURL(for: recording))
        } catch {
            print("TrueStory: could not save reference: \(error)")
            return nil
        }
        recordings.insert(recording, at: 0)
        Storage.write(recordings, to: indexURL)
        return recording
    }

    func delete(_ recording: ReferenceRecording) {
        try? FileManager.default.removeItem(at: audioURL(for: recording))
        recordings.removeAll { $0.id == recording.id }
        Storage.write(recordings, to: indexURL)
    }
}
