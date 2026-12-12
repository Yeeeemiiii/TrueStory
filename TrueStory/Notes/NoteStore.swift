import Foundation
import PencilKit

/// Loads and saves notes as JSON files in Documents/Notes. Works fully offline.
@MainActor
final class NoteStore: ObservableObject {
    @Published private(set) var notes: [Note] = []

    private let directory = Storage.directory("Notes")

    init() {
        load()
    }

    func load() {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        notes = files
            .filter { $0.pathExtension == "json" }
            .compactMap { Storage.read(Note.self, from: $0) }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    func note(id: UUID) -> Note? {
        notes.first { $0.id == id }
    }

    @discardableResult
    func createNote() -> Note {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        let note = Note(title: "Note \(formatter.string(from: Date()))")
        save(note)
        return note
    }

    func save(_ note: Note) {
        Storage.write(note, to: url(for: note.id))
        if let index = notes.firstIndex(where: { $0.id == note.id }) {
            notes[index] = note
        } else {
            notes.insert(note, at: 0)
        }
    }

    /// Apply a change to a note and save it.
    func update(_ id: UUID, touch: Bool = true, _ change: (inout Note) -> Void) {
        guard var note = note(id: id) else { return }
        change(&note)
        if touch { note.updatedAt = Date() }
        save(note)
    }

    func updateDrawing(_ id: UUID, drawing: PKDrawing) {
        let data = drawing.dataRepresentation()
        guard let note = note(id: id), note.drawingData != data else { return }
        update(id) { $0.drawingData = data }
    }

    func delete(_ id: UUID) {
        try? FileManager.default.removeItem(at: url(for: id))
        notes.removeAll { $0.id == id }
    }

    private func url(for id: UUID) -> URL {
        directory.appendingPathComponent("\(id.uuidString).json")
    }
}
