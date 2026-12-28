import SwiftUI
import PencilKit

/// A section of a notebook (one class or lecture), shown one page at a time like GoodNotes.
/// Coloured tabs along the top switch between the notebook's sections, like OneNote.
struct SectionView: View {
    let sectionID: UUID
    /// Switches the sidebar selection to another section of the same notebook.
    var onSelectSection: (UUID) -> Void

    @EnvironmentObject private var store: NoteStore
    @State private var currentPageID: UUID?
    @State private var showPageStrip = true
    @State private var confirmDeletePage = false
    @State private var newSectionFor: Notebook?
    @State private var renamingSection: NotebookSection?
    @State private var reminderMessage: String?

    private var section: NotebookSection? { store.section(id: sectionID) }
    private var notebook: Notebook? { store.notebook(containingSection: sectionID) }
    private var pages: [Note] { store.pages(in: sectionID) }
    private var currentIndex: Int? { pages.firstIndex { $0.id == currentPageID } }

    var body: some View {
        Group {
            if let notebook, let section, let pageID = currentPageID, store.note(id: pageID) != nil {
                VStack(spacing: 0) {
                    SectionTabs(notebook: notebook, selected: sectionID, onSelect: onSelectSection) {
                        newSectionFor = notebook
                    }
                    NoteEditorView(noteID: pageID, paper: notebook.paper,
                                   onNextPage: { turn(by: 1) }, onPreviousPage: { turn(by: -1) })
                    if showPageStrip {
                        PageStrip(pages: pages, currentPageID: pageID, color: section.color.color) { id in
                            currentPageID = id
                        } onAdd: {
                            addPage()
                        }
                    }
                    pageBar(section: section)
                }
                .navigationTitle("\(notebook.title) › \(section.title)")
                .navigationBarTitleDisplayMode(.inline)
                .toolbarRole(.editor)
            } else {
                ProgressView()
            }
        }
        .onAppear(perform: openSection)
        .onChange(of: sectionID) { _, _ in
            currentPageID = nil
            openSection()
        }
        .onChange(of: currentPageID) { _, newID in
            guard let newID else { return }
            store.updateSection(sectionID) { $0.lastPageID = newID }
        }
        .sheet(item: $newSectionFor) { notebook in
            SectionEditorSheet(title: "New section", initialName: "", initialColor: notebook.sections.last?.color.next ?? notebook.color) { name, color in
                if let section = store.addSection(to: notebook.id, title: name, color: color) {
                    onSelectSection(section.id)
                }
            }
            .appStyle()
        }
        .sheet(item: $renamingSection) { section in
            SectionEditorSheet(title: "Edit section", initialName: section.title, initialColor: section.color) { name, color in
                store.updateSection(section.id) {
                    $0.title = name
                    $0.color = color
                }
            }
            .appStyle()
        }
        .alert(reminderMessage ?? "", isPresented: Binding(get: { reminderMessage != nil },
                                                            set: { if !$0 { reminderMessage = nil } })) {
            Button("OK", role: .cancel) {}
        }
        .confirmationDialog("Delete this page?", isPresented: $confirmDeletePage, titleVisibility: .visible) {
            Button("Delete page", role: .destructive, action: deleteCurrentPage)
        } message: {
            Text("The ink on this page will be removed from your iPad. This can't be undone.")
        }
    }

    private func pageBar(section: NotebookSection) -> some View {
        HStack(spacing: 14) {
            Button { turn(by: -1) } label: {
                Image(systemName: "chevron.left").frame(width: 32, height: 32)
            }
            .disabled((currentIndex ?? 0) == 0)
            Text("Page \((currentIndex ?? 0) + 1) of \(pages.count)")
                .font(.app(.callout, weight: .semibold))
                .monospacedDigit()
            Button { turn(by: 1) } label: {
                Image(systemName: "chevron.right").frame(width: 32, height: 32)
            }
            .disabled((currentIndex ?? 0) >= pages.count - 1)

            Spacer()

            Button {
                addPage()
            } label: {
                Label("Add page", systemImage: "doc.badge.plus")
            }
            .buttonStyle(.borderedProminent)

            Menu {
                Toggle(isOn: $showPageStrip) {
                    Label("Show page overview", systemImage: "rectangle.grid.1x2")
                }
                if let notebook {
                    Picker(selection: Binding(get: { notebook.paper },
                                              set: { paper in store.updateNotebook(notebook.id) { $0.paper = paper } })) {
                        ForEach(PaperStyle.allCases) { Text($0.label).tag($0) }
                    } label: {
                        Label("Paper", systemImage: "doc.richtext")
                    }
                }
                Menu {
                    ForEach(ReminderChoice.allCases) { choice in
                        Button(choice.label) { Task { await remind(choice, section: section) } }
                    }
                } label: {
                    Label("Remind me to review", systemImage: "bell")
                }
                Button {
                    renamingSection = section
                } label: {
                    Label("Rename section", systemImage: "pencil")
                }
                Divider()
                Button(role: .destructive) {
                    confirmDeletePage = true
                } label: {
                    Label("Delete this page", systemImage: "trash")
                }
                .disabled(pages.count <= 1)
            } label: {
                Image(systemName: "ellipsis.circle").font(.app(.title3))
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private func remind(_ choice: ReminderChoice, section: NotebookSection) async {
        let name = notebook.map { "\($0.title) › \(section.title)" } ?? section.title
        let date = choice.date()
        if await StudyReminders.shared.remindToReview(sectionID: section.id, name: name, at: date) {
            reminderMessage = "Reminder set for \(date.formatted(date: .abbreviated, time: .shortened))."
        } else {
            reminderMessage = "TrueStory isn't allowed to send notifications. Turn them on in the iPad's Settings › Notifications › TrueStory."
        }
    }

    private func openSection() {
        var pages = self.pages
        if pages.isEmpty {
            store.addPage(toSection: sectionID, after: nil)
            pages = self.pages
        }
        if let last = section?.lastPageID, pages.contains(where: { $0.id == last }) {
            currentPageID = last
        } else {
            currentPageID = pages.first?.id
        }
    }

    private func turn(by step: Int) {
        guard let index = currentIndex else { return }
        let target = index + step
        guard pages.indices.contains(target) else { return }
        withAnimation(.easeInOut(duration: 0.15)) {
            currentPageID = pages[target].id
        }
    }

    private func addPage() {
        let page = store.addPage(toSection: sectionID, after: currentPageID)
        currentPageID = page.id
    }

    private func deleteCurrentPage() {
        guard let index = currentIndex, pages.count > 1 else { return }
        let id = pages[index].id
        let next = index + 1 < pages.count ? pages[index + 1].id : pages[index - 1].id
        currentPageID = next
        store.delete(id)
    }
}

/// OneNote-style coloured tabs, one per section of the notebook.
private struct SectionTabs: View {
    let notebook: Notebook
    let selected: UUID
    let onSelect: (UUID) -> Void
    let onAdd: () -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(notebook.sections) { section in
                    let isSelected = section.id == selected
                    Button {
                        onSelect(section.id)
                    } label: {
                        Text(section.title)
                            .font(.app(.callout, weight: isSelected ? .bold : .medium))
                            .foregroundStyle(isSelected ? Color.white : Color.primary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(section.color.color.opacity(isSelected ? 1 : 0.22),
                                        in: UnevenRoundedRectangle(topLeadingRadius: 8, topTrailingRadius: 8))
                    }
                    .buttonStyle(.plain)
                }
                Button(action: onAdd) {
                    Label("Section", systemImage: "plus")
                        .font(.app(.callout, weight: .semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
        .background(.bar)
        .overlay(alignment: .bottom) {
            Rectangle().fill(notebook.sections.first { $0.id == selected }?.color.color ?? .clear).frame(height: 3)
        }
    }
}

/// Small pictures of every page in the section, like GoodNotes' page overview.
private struct PageStrip: View {
    let pages: [Note]
    let currentPageID: UUID
    let color: Color
    let onSelect: (UUID) -> Void
    let onAdd: () -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(Array(pages.enumerated()), id: \.element.id) { index, page in
                        Button {
                            onSelect(page.id)
                        } label: {
                            VStack(spacing: 4) {
                                PageThumbnail(note: page)
                                    .overlay(RoundedRectangle(cornerRadius: 3)
                                        .stroke(page.id == currentPageID ? color : Color.secondary.opacity(0.3),
                                                lineWidth: page.id == currentPageID ? 3 : 1))
                                Text("\(index + 1)")
                                    .font(.app(.caption, weight: page.id == currentPageID ? .bold : .regular))
                                    .foregroundStyle(page.id == currentPageID ? color : .secondary)
                            }
                        }
                        .buttonStyle(.plain)
                        .id(page.id)
                    }
                    Button(action: onAdd) {
                        RoundedRectangle(cornerRadius: 3)
                            .strokeBorder(Color.secondary.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                            .frame(width: 64, height: 90)
                            .overlay(Image(systemName: "plus").font(.app(.title3)).foregroundStyle(.secondary))
                            .padding(.bottom, 18)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Add page")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            .frame(height: 128)
            .background(Color(uiColor: .systemGray6))
            .onAppear { proxy.scrollTo(currentPageID, anchor: .center) }
            .onChange(of: currentPageID) { _, id in
                withAnimation { proxy.scrollTo(id, anchor: .center) }
            }
        }
    }
}

/// A small picture of one page.
struct PageThumbnail: View {
    let note: Note
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Color.white
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
            }
        }
        .frame(width: 64, height: 64 * PageSize.height / PageSize.width)
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
        .task(id: note.updatedAt) {
            let drawing = note.drawing
            image = drawing.strokes.isEmpty ? nil : InkRenderer.image(of: drawing, in: PageSize.rect, scale: 0.2)
        }
    }
}

/// Name and colour for a new or renamed section.
struct SectionEditorSheet: View {
    let title: String
    let onSave: (String, NotebookColor) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var color: NotebookColor

    init(title: String, initialName: String, initialColor: NotebookColor, onSave: @escaping (String, NotebookColor) -> Void) {
        self.title = title
        self.onSave = onSave
        _name = State(initialValue: initialName)
        _color = State(initialValue: initialColor)
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Class or lecture, e.g. Lecture 3", text: $name)
                ColorChoice(color: $color)
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(name.trimmingCharacters(in: .whitespaces), color)
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

/// Name, colour and paper for a new or edited notebook.
struct NotebookEditorSheet: View {
    let existing: Notebook?
    let onSave: (_ title: String, _ color: NotebookColor, _ paper: PaperStyle, _ firstSection: String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var firstSection = "Lecture 1"
    @State private var color: NotebookColor
    @State private var paper: PaperStyle

    init(existing: Notebook?, onSave: @escaping (String, NotebookColor, PaperStyle, String) -> Void) {
        self.existing = existing
        self.onSave = onSave
        _name = State(initialValue: existing?.title ?? "")
        _color = State(initialValue: existing?.color ?? .teal)
        _paper = State(initialValue: existing?.paper ?? .ruled)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Subject") {
                    TextField("e.g. Biology", text: $name)
                }
                if existing == nil {
                    Section {
                        TextField("e.g. Lecture 1", text: $firstSection)
                    } header: {
                        Text("First section")
                    } footer: {
                        Text("Each class or lecture gets its own section. You can add more any time with the + tab.")
                    }
                }
                Section("Colour") {
                    ColorChoice(color: $color)
                }
                Section("Paper") {
                    Picker("Paper", selection: $paper) {
                        ForEach(PaperStyle.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
            }
            .navigationTitle(existing == nil ? "New notebook" : "Edit notebook")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(existing == nil ? "Create" : "Save") {
                        let section = firstSection.trimmingCharacters(in: .whitespaces)
                        onSave(name.trimmingCharacters(in: .whitespaces), color, paper, section.isEmpty ? "Lecture 1" : section)
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

private struct ColorChoice: View {
    @Binding var color: NotebookColor

    var body: some View {
        HStack(spacing: 12) {
            ForEach(NotebookColor.allCases) { option in
                Circle()
                    .fill(option.color)
                    .frame(width: 30, height: 30)
                    .overlay(Circle().stroke(Color.primary, lineWidth: option == color ? 3 : 0).padding(-4))
                    .onTapGesture { color = option }
                    .accessibilityLabel(option.rawValue)
                    .accessibilityAddTraits(option == color ? .isSelected : [])
            }
        }
        .padding(.vertical, 6)
    }
}

/// Quick choices for "Remind me to review".
enum ReminderChoice: String, CaseIterable, Identifiable {
    case tonight, tomorrow, threeDays, nextWeek

    var id: String { rawValue }

    var label: String {
        switch self {
        case .tonight: return "This evening"
        case .tomorrow: return "Tomorrow"
        case .threeDays: return "In 3 days"
        case .nextWeek: return "In a week"
        }
    }

    /// At your daily review time (7 pm unless you changed it).
    func date(from now: Date = Date()) -> Date {
        let minutes = UserDefaults.standard.object(forKey: ReminderSettings.dailyMinutes) as? Int ?? ReminderSettings.defaultMinutes
        let calendar = Calendar.current
        let days: Int
        switch self {
        case .tonight: days = 0
        case .tomorrow: days = 1
        case .threeDays: days = 3
        case .nextWeek: days = 7
        }
        let day = calendar.date(byAdding: .day, value: days, to: now) ?? now
        var date = calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day) ?? day
        if date <= now { date = now.addingTimeInterval(3600) } // "this evening" when it's already late
        return date
    }
}
