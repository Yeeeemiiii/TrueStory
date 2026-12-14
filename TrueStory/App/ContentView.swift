import SwiftUI

enum SidebarItem: Hashable {
    case note(UUID)
    case memo(UUID)
}

/// The main screen: notes and voice memos on the left, the selected one on the right.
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

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            NavigationStack {
                detail
            }
        }
        .sheet(isPresented: $showSettings) { SettingsView().environmentObject(glyphs) }
        .sheet(isPresented: $showRecorder) {
            RecordSheet { id in selection = .memo(id) }
                .environmentObject(memos)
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

            Section("Notes") {
                ForEach(notes.notes) { note in
                    NavigationLink(value: SidebarItem.note(note.id)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(note.title).lineLimit(1)
                            HStack(spacing: 6) {
                                Text(note.updatedAt.formatted(date: .abbreviated, time: .shortened))
                                if note.correctionStatus == .readyToReview {
                                    Image(systemName: "sparkles").foregroundStyle(Color.accentColor)
                                } else if note.correctionStatus == .waitingForServer {
                                    Image(systemName: "clock").foregroundStyle(.orange)
                                }
                            }
                            .font(.app(.caption))
                            .foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete { offsets in
                    for index in offsets { notes.delete(notes.notes[index].id) }
                }
                Button {
                    selection = .note(notes.createNote().id)
                } label: {
                    Label("New note", systemImage: "square.and.pencil")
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
        case .note(let id):
            NoteEditorView(noteID: id).id(id)
        case .memo(let id):
            MemoDetailView(memoID: id).id(id)
        case nil:
            ContentUnavailableView {
                Label("TrueStory", systemImage: "pencil.and.scribble")
            } description: {
                Text("Write a note with your Apple Pencil or record a voice memo.")
            } actions: {
                Button("New note") { selection = .note(notes.createNote().id) }
                    .buttonStyle(.borderedProminent)
                Button("Record a memo") { showRecorder = true }
            }
        }
    }
}
