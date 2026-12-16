import Foundation
import PencilKit

/// Loads and saves notebooks, sections and pages. Works fully offline.
///
/// Like Microsoft OneNote: a notebook per subject, a section per class or lecture,
/// and pages inside each section. Pages are stored one file each in Documents/Notes,
/// notebooks (with their sections) in Documents/Notebooks.
@MainActor
final class NoteStore: ObservableObject {
    /// Every page of every notebook.
    @Published private(set) var notes: [Note] = []
    @Published private(set) var notebooks: [Notebook] = []

    private let directory = Storage.directory("Notes")
    private let notebookDirectory = Storage.directory("Notebooks")

    init() {
        load()
        moveLooseNotesIntoNotebook()
    }

    func load() {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        notes = files
            .filter { $0.pathExtension == "json" }
            .compactMap { Storage.read(Note.self, from: $0) }
            .sorted { $0.updatedAt > $1.updatedAt }
        let notebookFiles = (try? FileManager.default.contentsOfDirectory(at: notebookDirectory, includingPropertiesForKeys: nil)) ?? []
        notebooks = notebookFiles
            .filter { $0.pathExtension == "json" }
            .compactMap { Storage.read(Notebook.self, from: $0) }
            .sorted { $0.createdAt < $1.createdAt }
    }

    // MARK: Looking things up

    func note(id: UUID) -> Note? {
        notes.first { $0.id == id }
    }

    func notebook(id: UUID) -> Notebook? {
        notebooks.first { $0.id == id }
    }

    func section(id: UUID) -> NotebookSection? {
        notebooks.lazy.flatMap(\.sections).first { $0.id == id }
    }

    func notebook(containingSection sectionID: UUID) -> Notebook? {
        notebooks.first { $0.sections.contains { $0.id == sectionID } }
    }

    /// The pages of a section, in order.
    func pages(in sectionID: UUID) -> [Note] {
        notes.filter { $0.sectionID == sectionID }.sorted { a, b in
            let orderA = a.order ?? 0, orderB = b.order ?? 0
            return orderA != orderB ? orderA < orderB : a.createdAt < b.createdAt
        }
    }

    func pageCount(inNotebook notebook: Notebook) -> Int {
        let ids = Set(notebook.sections.map(\.id))
        return notes.filter { $0.sectionID.map(ids.contains) ?? false }.count
    }

    /// "Biology › Lecture 3 › Page 2"
    func displayName(for note: Note) -> String {
        guard let sectionID = note.sectionID,
              let notebook = notebook(containingSection: sectionID),
              let section = section(id: sectionID) else { return note.title }
        let number = (pages(in: sectionID).firstIndex { $0.id == note.id } ?? 0) + 1
        return "\(notebook.title) › \(section.title) › Page \(number)"
    }

    // MARK: Notebooks and sections

    @discardableResult
    func createNotebook(title: String, color: NotebookColor, paper: PaperStyle, firstSection: String) -> Notebook {
        let notebook = Notebook(title: title, color: color, paper: paper)
        saveNotebook(notebook)
        addSection(to: notebook.id, title: firstSection, color: color)
        return self.notebook(id: notebook.id) ?? notebook
    }

    func updateNotebook(_ id: UUID, _ change: (inout Notebook) -> Void) {
        guard var notebook = notebook(id: id) else { return }
        change(&notebook)
        saveNotebook(notebook)
    }

    /// Deletes a notebook with all its sections and pages.
    func deleteNotebook(_ id: UUID) {
        guard let notebook = notebook(id: id) else { return }
        for section in notebook.sections { deletePagesOfSection(section.id) }
        try? FileManager.default.removeItem(at: notebookURL(id))
        notebooks.removeAll { $0.id == id }
    }

    /// Adds a section (a class or lecture) with one empty page.
    @discardableResult
    func addSection(to notebookID: UUID, title: String, color: NotebookColor? = nil) -> NotebookSection? {
        guard let notebook = notebook(id: notebookID) else { return nil }
        let colour = color ?? notebook.sections.last?.color.next ?? notebook.color
        var section = NotebookSection(title: title, color: colour)
        let page = addPage(toSection: section.id, after: nil)
        section.lastPageID = page.id
        updateNotebook(notebookID) { $0.sections.append(section) }
        return section
    }

    func updateSection(_ sectionID: UUID, _ change: (inout NotebookSection) -> Void) {
        guard let notebook = notebook(containingSection: sectionID) else { return }
        updateNotebook(notebook.id) { notebook in
            if let index = notebook.sections.firstIndex(where: { $0.id == sectionID }) {
                change(&notebook.sections[index])
            }
        }
    }

    func moveSections(in notebookID: UUID, from offsets: IndexSet, to destination: Int) {
        updateNotebook(notebookID) { $0.sections.move(fromOffsets: offsets, toOffset: destination) }
    }

    /// Deletes a section and its pages.
    func deleteSection(_ sectionID: UUID) {
        guard let notebook = notebook(containingSection: sectionID) else { return }
        deletePagesOfSection(sectionID)
        updateNotebook(notebook.id) { $0.sections.removeAll { $0.id == sectionID } }
    }

    // MARK: Pages

    /// Adds an empty page after the given page, or at the end.
    @discardableResult
    func addPage(toSection sectionID: UUID, after pageID: UUID?) -> Note {
        let pages = pages(in: sectionID)
        var order = (pages.last?.order ?? Double(pages.count - 1)) + 1
        if let pageID, let index = pages.firstIndex(where: { $0.id == pageID }) {
            let current = pages[index].order ?? Double(index)
            if index + 1 < pages.count {
                order = (current + (pages[index + 1].order ?? Double(index + 1))) / 2
            } else {
                order = current + 1
            }
        }
        var page = Note(title: "")
        page.sectionID = sectionID
        page.order = order
        save(page)
        return page
    }

    func save(_ note: Note) {
        Storage.write(note, to: url(for: note.id))
        if let index = notes.firstIndex(where: { $0.id == note.id }) {
            notes[index] = note
        } else {
            notes.insert(note, at: 0)
        }
    }

    /// Apply a change to a page and save it.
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

    private func deletePagesOfSection(_ sectionID: UUID) {
        for page in pages(in: sectionID) { delete(page.id) }
    }

    private func saveNotebook(_ notebook: Notebook) {
        Storage.write(notebook, to: notebookURL(notebook.id))
        if let index = notebooks.firstIndex(where: { $0.id == notebook.id }) {
            notebooks[index] = notebook
        } else {
            notebooks.append(notebook)
        }
    }

    private func url(for id: UUID) -> URL {
        directory.appendingPathComponent("\(id.uuidString).json")
    }

    private func notebookURL(_ id: UUID) -> URL {
        notebookDirectory.appendingPathComponent("\(id.uuidString).json")
    }

    // MARK: Moving older notes into a notebook

    /// Notes made before notebooks existed go into "My notes › Earlier notes".
    /// A long note is cut into pages of paper size, so nothing is lost.
    private func moveLooseNotesIntoNotebook() {
        let validSections = Set(notebooks.flatMap(\.sections).map(\.id))
        let loose = notes
            .filter { $0.sectionID.map { !validSections.contains($0) } ?? true }
            .sorted { $0.createdAt < $1.createdAt }
        guard !loose.isEmpty else { return }

        var notebook = Notebook(title: "My notes", color: .teal, paper: .ruled)
        var section = NotebookSection(title: "Earlier notes", color: .teal)
        var order = 0.0
        for note in loose {
            let parts = Self.splitIntoPages(note.drawing)
            for (index, part) in parts.enumerated() {
                var page = index == 0 ? note : Note(title: "")
                page.sectionID = section.id
                page.order = order
                page.drawingData = part.dataRepresentation()
                if parts.count > 1 {
                    // The suggestion and undo were for the whole long note, not for one page.
                    page.proposal = nil
                    page.correctionStatus = .idle
                    page.previousDrawingData = nil
                    if index > 0 { page.text = nil }
                }
                save(page)
                order += 1
            }
        }
        section.lastPageID = pages(in: section.id).first?.id
        notebook.sections = [section]
        saveNotebook(notebook)
    }

    /// Shrinks ink that is wider than a page, then cuts it into page-sized pieces.
    static func splitIntoPages(_ drawing: PKDrawing) -> [PKDrawing] {
        guard !drawing.strokes.isEmpty else { return [drawing] }
        var strokes = drawing.strokes
        let maxX = drawing.bounds.maxX
        if maxX > PageSize.width - 10 {
            let factor = (PageSize.width - 20) / maxX
            let scale = CGAffineTransform(scaleX: factor, y: factor)
            strokes = strokes.map { stroke in
                var stroke = stroke
                stroke.transform = stroke.transform.concatenating(scale)
                return stroke
            }
        }
        var buckets: [Int: [PKStroke]] = [:]
        for stroke in strokes {
            let bucket = max(0, Int(stroke.renderBounds.midY / PageSize.height))
            var moved = stroke
            if bucket > 0 {
                moved.transform = stroke.transform.concatenating(
                    CGAffineTransform(translationX: 0, y: -CGFloat(bucket) * PageSize.height))
            }
            buckets[bucket, default: []].append(moved)
        }
        return buckets.keys.sorted().map { PKDrawing(strokes: buckets[$0] ?? []) }
    }
}
