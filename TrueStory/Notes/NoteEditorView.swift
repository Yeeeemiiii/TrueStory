import SwiftUI
import PencilKit

/// One handwritten page: the paper canvas, plus "Check writing" to correct and rewrite it.
/// The surrounding section view changes `noteID` to turn pages, keeping the same canvas and pen.
struct NoteEditorView: View {
    let noteID: UUID
    var paper: PaperStyle = .ruled
    var onNextPage: () -> Void = {}
    var onPreviousPage: () -> Void = {}

    @EnvironmentObject private var store: NoteStore
    @EnvironmentObject private var glyphs: GlyphStore
    @EnvironmentObject private var memos: MemoStore
    @EnvironmentObject private var references: YorubaReferenceStore
    @AppStorage(SettingsKeys.pencilOnly) private var pencilOnly = true
    @State private var drawing = PKDrawing()
    @State private var loaded = false
    @State private var isChecking = false
    @State private var review: ReviewModel?
    @State private var errorMessage: String?
    @State private var showText = false
    @State private var practiceSource: PracticeSource?
    @State private var isPreparingPractice = false

    private var note: Note? { store.note(id: noteID) }

    var body: some View {
        VStack(spacing: 0) {
            statusBanner
            PageCanvas(drawing: $drawing, pageID: noteID, pencilOnly: pencilOnly, paper: paper,
                       onSwipeToNext: onNextPage, onSwipeToPrevious: onPreviousPage)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .top) {
                    if drawing.strokes.isEmpty {
                        Text(pencilOnly ? "Write anywhere on this page with your Apple Pencil" : "Write anywhere on this page")
                            .font(.app(.title3))
                            .foregroundStyle(.gray.opacity(0.6))
                            .padding(.top, 70)
                            .allowsHitTesting(false)
                    }
                }
                .ignoresSafeArea(.container, edges: .bottom)
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if note?.previousDrawingData != nil {
                    Button {
                        undoRewrite()
                    } label: {
                        Label("Undo rewrite", systemImage: "arrow.uturn.backward.circle")
                    }
                }
                Button {
                    showText = true
                } label: {
                    Label("Text", systemImage: "doc.plaintext")
                }
                Button {
                    Task { await preparePractice() }
                } label: {
                    if isPreparingPractice {
                        ProgressView()
                    } else {
                        Label("Practise", systemImage: "waveform.and.mic")
                    }
                }
                .disabled(isPreparingPractice || (drawing.strokes.isEmpty && (note?.text ?? "").isEmpty))
                Button {
                    Task { await check() }
                } label: {
                    if isChecking {
                        ProgressView()
                    } else {
                        Label("Check writing", systemImage: "text.badge.checkmark")
                    }
                }
                .disabled(isChecking || drawing.strokes.isEmpty)
            }
        }
        .onAppear(perform: load)
        .onChange(of: noteID) { _, _ in
            review = nil
            showText = false
            load()
        }
        .onChange(of: drawing) { _, newDrawing in
            guard loaded else { return }
            store.updateDrawing(noteID, drawing: newDrawing)
        }
        .sheet(item: $review) { model in
            ReviewSheet(model: model) { text, language, newDrawing in
                approve(text: text, language: language, newDrawing: newDrawing)
            }
            .environmentObject(glyphs)
        }
        .sheet(item: $practiceSource) { source in
            PracticeView(source: source)
                .environmentObject(store)
                .environmentObject(memos)
                .environmentObject(references)
        }
        .sheet(isPresented: $showText) {
            NoteTextSheet(note: note, title: note.map(store.displayName(for:)) ?? "Text")
        }
        .alert("Something went wrong", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    @ViewBuilder
    private var statusBanner: some View {
        switch note?.correctionStatus ?? .idle {
        case .waitingForServer:
            banner("Waiting for your Mac mini. TrueStory will check this note when it's reachable.",
                   icon: "clock", color: .orange)
        case .readyToReview:
            Button {
                openProposal()
            } label: {
                banner("Corrections are ready. Tap to review.", icon: "sparkles", color: .accentColor)
            }
            .buttonStyle(.plain)
        case .idle:
            EmptyView()
        }
    }

    private func banner(_ text: String, icon: String, color: Color) -> some View {
        Label(text, systemImage: icon)
            .font(.app(.callout, weight: .semibold))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal)
            .padding(.vertical, 10)
            .background(color.opacity(0.15))
    }

    private func load() {
        loaded = false
        guard let note else { return }
        drawing = note.drawing
        DispatchQueue.main.async { loaded = true }
    }

    /// Reads the handwriting, asks the AI for corrections and opens the review.
    private func check() async {
        isChecking = true
        defer { isChecking = false }
        let snapshot = drawing
        do {
            let page = try await HandwritingRecognizer.recognize(snapshot)
            guard !page.isEmpty else {
                errorMessage = "TrueStory couldn't find any writing to read on this page."
                return
            }
            do {
                let service = try CorrectionServiceFactory.current()
                let result = try await service.correct(page.text)
                review = ReviewModel(page: page, correctedText: result.correctedText,
                                     language: result.language, drawing: snapshot)
            } catch let error as CorrectionError where error.isUnreachable {
                store.update(noteID, touch: false) { $0.correctionStatus = .waitingForServer }
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func openProposal() {
        guard let note, let proposal = note.proposal else { return }
        if proposal.drawingFingerprint == Note.fingerprint(of: note.drawingData) {
            review = ReviewModel(page: proposal.page, correctedText: proposal.correctedText,
                                 language: proposal.language, drawing: note.drawing)
        } else {
            // You kept writing since then, so check again.
            store.update(noteID, touch: false) {
                $0.proposal = nil
                $0.correctionStatus = .idle
            }
            Task { await check() }
        }
    }

    private func approve(text: String, language: String, newDrawing: PKDrawing?) {
        let before = drawing
        store.update(noteID) {
            $0.text = text
            $0.language = language
            $0.proposal = nil
            $0.correctionStatus = .idle
            if let newDrawing {
                $0.previousDrawingData = before.dataRepresentation()
                $0.drawingData = newDrawing.dataRepresentation()
            }
        }
        if let newDrawing {
            drawing = newDrawing
        }
    }

    /// Practise reading this note aloud: its approved text, or the handwriting read on the spot.
    private func preparePractice() async {
        guard let note else { return }
        if let text = note.text, !text.isEmpty {
            practiceSource = PracticeSource(title: store.displayName(for: note), text: text,
                                            language: PracticeText.language(of: text, code: note.language))
            return
        }
        isPreparingPractice = true
        defer { isPreparingPractice = false }
        do {
            let page = try await HandwritingRecognizer.recognize(drawing)
            guard !page.isEmpty else {
                errorMessage = "TrueStory couldn't find any writing to practise on this page."
                return
            }
            practiceSource = PracticeSource(title: store.displayName(for: note), text: page.text,
                                            language: PracticeText.language(of: page.text, code: nil))
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func undoRewrite() {
        guard let data = note?.previousDrawingData, let previous = try? PKDrawing(data: data) else { return }
        store.update(noteID) {
            $0.drawingData = data
            $0.previousDrawingData = nil
        }
        drawing = previous
    }
}

/// Shows the approved text of a note so you can copy it.
private struct NoteTextSheet: View {
    let note: Note?
    let title: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let text = note?.text, !text.isEmpty {
                        Label(AppLanguage.name(forCode: note?.language), systemImage: "globe")
                            .foregroundStyle(.secondary)
                        Text(text)
                            .textSelection(.enabled)
                    } else {
                        Text("No text yet. Tap “Check writing” and approve the result to save the text of this note.")
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                if let text = note?.text, !text.isEmpty {
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            UIPasteboard.general.string = text
                        } label: {
                            Label("Copy", systemImage: "doc.on.doc")
                        }
                    }
                }
            }
        }
        .appStyle()
    }
}
