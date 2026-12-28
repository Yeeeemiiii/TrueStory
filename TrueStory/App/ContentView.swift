import SwiftUI

enum SidebarItem: Hashable {
    /// A section of a notebook (one class or lecture).
    case section(UUID)
    case memo(UUID)
}

/// The main screen: notebooks (with their sections) and voice memos on the left,
/// the selected section or memo on the right.
struct ContentView: View {
    @EnvironmentObject private var notes: NoteStore
    @EnvironmentObject private var memos: MemoStore
    @EnvironmentObject private var glyphs: GlyphStore
    @EnvironmentObject private var references: YorubaReferenceStore
    @Environment(\.scenePhase) private var scenePhase

    @State private var selection: SidebarItem?
    @State private var showSettings = false
    @State private var showRecorder = false
    @State private var showPractice = false
    @State private var showNewNotebook = false
    @State private var editingNotebook: Notebook?
    @State private var deletingNotebook: Notebook?
    @State private var addingSectionTo: Notebook?
    @State private var deletingSection: NotebookSection?
    @State private var expanded: Set<UUID> = []
    @ObservedObject private var reminders = StudyReminders.shared

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            NavigationStack {
                detail
            }
        }
        .sheet(isPresented: $showSettings) { SettingsView().environmentObject(glyphs).environmentObject(notes) }
        .sheet(isPresented: $showRecorder) {
            RecordSheet { id in selection = .memo(id) }
                .environmentObject(memos)
        }
        .sheet(isPresented: $showNewNotebook) {
            NotebookEditorSheet(existing: nil) { title, color, paper, firstSection in
                let notebook = notes.createNotebook(title: title, color: color, paper: paper, firstSection: firstSection)
                expanded.insert(notebook.id)
                if let section = notebook.sections.first { selection = .section(section.id) }
            }
            .appStyle()
        }
        .sheet(item: $editingNotebook) { notebook in
            NotebookEditorSheet(existing: notebook) { title, color, paper, _ in
                notes.updateNotebook(notebook.id) {
                    $0.title = title
                    $0.color = color
                    $0.paper = paper
                }
            }
            .appStyle()
        }
        .sheet(item: $addingSectionTo) { notebook in
            SectionEditorSheet(title: "New section", initialName: "",
                               initialColor: notebook.sections.last?.color.next ?? notebook.color) { name, color in
                if let section = notes.addSection(to: notebook.id, title: name, color: color) {
                    selection = .section(section.id)
                }
            }
            .appStyle()
        }
        .confirmationDialog("Delete “\(deletingNotebook?.title ?? "")”?",
                            isPresented: Binding(get: { deletingNotebook != nil }, set: { if !$0 { deletingNotebook = nil } }),
                            titleVisibility: .visible, presenting: deletingNotebook) { notebook in
            Button("Delete notebook and all its pages", role: .destructive) {
                if case .section(let id)? = selection, notebook.sections.contains(where: { $0.id == id }) { selection = nil }
                notes.deleteNotebook(notebook.id)
            }
        } message: { _ in
            Text("Every section and page in it is removed from your iPad. This can't be undone.")
        }
        .confirmationDialog("Delete section “\(deletingSection?.title ?? "")”?",
                            isPresented: Binding(get: { deletingSection != nil }, set: { if !$0 { deletingSection = nil } }),
                            titleVisibility: .visible, presenting: deletingSection) { section in
            Button("Delete section and its pages", role: .destructive) {
                if selection == .section(section.id) { selection = nil }
                notes.deleteSection(section.id)
            }
        } message: { _ in
            Text("All pages in this section are removed from your iPad. This can't be undone.")
        }
        .sheet(isPresented: $showPractice) { PracticeView().environmentObject(notes).environmentObject(memos).environmentObject(references) }
        .task {
            // Every couple of minutes, retry notes that waited for the Mac mini.
            while !Task.isCancelled {
                await CorrectionQueue.processPending(in: notes)
                try? await Task.sleep(for: .seconds(120))
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await CorrectionQueue.processPending(in: notes) }
            }
            if phase == .background || phase == .active {
                // Keeps study reminders pointing at your latest notes.
                Task { await reminders.reschedule(using: notes) }
            }
        }
        .onChange(of: reminders.sectionToOpen) { _, id in
            guard let id, let notebook = notes.notebook(containingSection: id) else { return }
            showSettings = false
            expanded.insert(notebook.id)
            selection = .section(id)
            reminders.sectionToOpen = nil
        }
    }

    private var sidebar: some View {
        List(selection: $selection) {
            if glyphs.library.isEmpty {
                Section {
                    Button {
                        showSettings = true
                    } label: {
                        Label("Teach TrueStory your handwriting so it can rewrite corrections for you.",
                              systemImage: "hand.draw")
                            .font(.app(.callout))
                    }
                }
            }

            Section("Notebooks") {
                ForEach(notes.notebooks) { notebook in
                    DisclosureGroup(isExpanded: Binding(
                        get: { expanded.contains(notebook.id) },
                        set: { isOpen in
                            if isOpen { expanded.insert(notebook.id) } else { expanded.remove(notebook.id) }
                        })) {
                        ForEach(notebook.sections) { section in
                            NavigationLink(value: SidebarItem.section(section.id)) {
                                sectionRow(section)
                            }
                            .contextMenu {
                                Button(role: .destructive) {
                                    deletingSection = section
                                } label: {
                                    Label("Delete section", systemImage: "trash")
                                }
                                .disabled(notebook.sections.count <= 1)
                            }
                        }
                        .onMove { from, to in notes.moveSections(in: notebook.id, from: from, to: to) }
                        Button {
                            addingSectionTo = notebook
                        } label: {
                            Label("New section", systemImage: "plus")
                                .font(.app(.callout))
                        }
                    } label: {
                        notebookRow(notebook)
                            .contextMenu {
                                Button {
                                    addingSectionTo = notebook
                                } label: {
                                    Label("New section", systemImage: "plus")
                                }
                                Button {
                                    editingNotebook = notebook
                                } label: {
                                    Label("Rename or change colour", systemImage: "pencil")
                                }
                                Button(role: .destructive) {
                                    deletingNotebook = notebook
                                } label: {
                                    Label("Delete notebook", systemImage: "trash")
                                }
                            }
                    }
                }
                Button {
                    showNewNotebook = true
                } label: {
                    Label("New notebook", systemImage: "book.closed")
                }
            }

            Section("Voice memos") {
                ForEach(memos.memos) { memo in
                    NavigationLink(value: SidebarItem.memo(memo.id)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(memo.title).lineLimit(1)
                            HStack(spacing: 6) {
                                Text(timeString(memo.duration))
                                if memo.status == .transcribing {
                                    ProgressView().controlSize(.mini)
                                }
                            }
                            .font(.app(.caption))
                            .foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete { offsets in
                    for index in offsets { memos.delete(memos.memos[index].id) }
                }
                Button {
                    showRecorder = true
                } label: {
                    Label("Record a memo", systemImage: "mic")
                }
                Button {
                    showPractice = true
                } label: {
                    Label("Practise pronunciation", systemImage: "waveform.and.mic")
                }
            }
        }
        .navigationTitle("TrueStory")
        .onAppear { expanded.formUnion(notes.notebooks.map(\.id)) }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showSettings = true
                } label: {
                    Label("Settings", systemImage: "gearshape")
                }
            }
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch selection {
        case .section(let id):
            SectionView(sectionID: id) { other in
                selection = .section(other)
            }
        case .memo(let id):
            MemoDetailView(memoID: id).id(id)
        case nil:
            ContentUnavailableView {
                Label("TrueStory", systemImage: "pencil.and.scribble")
            } description: {
                Text("Make a notebook for each subject, with a section for every class or lecture. Or record a voice memo.")
            } actions: {
                Button("New notebook") { showNewNotebook = true }
                    .buttonStyle(.borderedProminent)
                Button("Record a memo") { showRecorder = true }
            }
        }
    }

    private func notebookRow(_ notebook: Notebook) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "book.closed.fill")
                .foregroundStyle(notebook.color.color)
                .font(.app(.title3))
            VStack(alignment: .leading, spacing: 1) {
                Text(notebook.title).font(.app(.body, weight: .semibold)).lineLimit(1)
                Text("\(notebook.sections.count) section\(notebook.sections.count == 1 ? "" : "s") · \(notes.pageCount(inNotebook: notebook)) pages")
                    .font(.app(.caption))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func sectionRow(_ section: NotebookSection) -> some View {
        let pages = notes.pages(in: section.id)
        return HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2)
                .fill(section.color.color)
                .frame(width: 5, height: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(section.title).lineLimit(1)
                HStack(spacing: 6) {
                    Text("\(pages.count) page\(pages.count == 1 ? "" : "s")")
                    if pages.contains(where: { $0.correctionStatus == .readyToReview }) {
                        Image(systemName: "sparkles").foregroundStyle(Color.accentColor)
                    } else if pages.contains(where: { $0.correctionStatus == .waitingForServer }) {
                        Image(systemName: "clock").foregroundStyle(.orange)
                    }
                }
                .font(.app(.caption))
                .foregroundStyle(.secondary)
            }
        }
    }
}
