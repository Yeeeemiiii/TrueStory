import SwiftUI
import PencilKit

/// Everything needed to review one correction.
struct ReviewModel: Identifiable {
    let id = UUID()
    var page: RecognizedPage
    var correctedText: String
    var language: String
    var drawing: PKDrawing
}

/// The approve step: shows what changes, lets you edit the suggestion,
/// previews the rewrite in your handwriting, and changes nothing until you tap Approve.
struct ReviewSheet: View {
    let model: ReviewModel
    let onApprove: (_ text: String, _ language: String, _ newDrawing: PKDrawing?) -> Void

    @EnvironmentObject private var glyphs: GlyphStore
    @Environment(\.dismiss) private var dismiss
    @State private var editedText: String
    @State private var rewriteInk = true
    @State private var preview: HandwritingRewriter.Result?
    @State private var previewImage: UIImage?
    @State private var seed = UInt64.random(in: 1...UInt64.max)
    @State private var isEditing = false

    init(model: ReviewModel, onApprove: @escaping (_ text: String, _ language: String, _ newDrawing: PKDrawing?) -> Void) {
        self.model = model
        self.onApprove = onApprove
        _editedText = State(initialValue: model.correctedText)
    }

    private var oldWords: [String] { model.page.indexedWords.map(\.word.text) }
    private var newWords: [String] { WordDiff.words(in: editedText) }
    private var changes: [WordDiff.Change] { WordDiff.changes(from: oldWords, to: newWords) }
    private var synthesizer: HandwritingSynthesizer { HandwritingSynthesizer(library: glyphs.library) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack {
                        Label(AppLanguage.name(forCode: model.language), systemImage: "globe")
                        Spacer()
                        Text(changes.isEmpty ? "No mistakes found" : "\(changes.count) change(s)")
                            .foregroundStyle(changes.isEmpty ? .green : .orange)
                    }
                    .font(.app(.headline))

                    GroupBox("What TrueStory read") {
                        Text(originalAttributed)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }

                    GroupBox {
                        if isEditing {
                            TextEditor(text: $editedText)
                                .frame(minHeight: 140)
                                .scrollContentBackground(.hidden)
                        } else {
                            Text(correctedAttributed)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)
                        }
                    } label: {
                        HStack {
                            Text("Suggestion")
                            Spacer()
                            Button(isEditing ? "Done editing" : "Edit") { isEditing.toggle() }
                                .font(.app(.callout))
                        }
                    }

                    rewriteSection
                }
                .padding()
            }
            .navigationTitle("Review corrections")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Approve") {
                        let newDrawing = (rewriteInk && preview?.hasChanges == true) ? preview?.drawing : nil
                        onApprove(editedText, model.language, newDrawing)
                        dismiss()
                    }
                    .font(.app(.body, weight: .bold))
                }
            }
            .task(id: "\(editedText)|\(seed)|\(rewriteInk)") {
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled else { return }
                updatePreview()
            }
        }
        .appStyle()
    }

    @ViewBuilder
    private var rewriteSection: some View {
        let synth = synthesizer
        GroupBox("Rewrite in my handwriting") {
            VStack(alignment: .leading, spacing: 12) {
                if synth.isEmpty {
                    Text("Teach TrueStory your handwriting first (Settings › Your handwriting). Until then, approving saves the corrected text but leaves your ink as it is.")
                        .foregroundStyle(.secondary)
                } else {
                    Toggle("Replace the changed words with my handwriting", isOn: $rewriteInk)
                        .disabled(changes.isEmpty)
                    if rewriteInk, let preview {
                        if let previewImage {
                            Image(uiImage: previewImage)
                                .resizable()
                                .scaledToFit()
                                .frame(maxHeight: 420)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.3)))
                        }
                        if !preview.missingCharacters.isEmpty {
                            Label("Missing letters: \(String(preview.missingCharacters.sorted())). Words with them keep your original ink. Add them in Settings › Your handwriting.",
                                  systemImage: "exclamationmark.triangle")
                                .foregroundStyle(.orange)
                                .font(.app(.callout))
                        }
                        Button {
                            seed = UInt64.random(in: 1...UInt64.max)
                        } label: {
                            Label("Try another variation", systemImage: "shuffle")
                        }
                        .disabled(!preview.hasChanges)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func updatePreview() {
        let synth = synthesizer
        guard rewriteInk, !synth.isEmpty, !changes.isEmpty else {
            preview = nil
            previewImage = nil
            return
        }
        let result = HandwritingRewriter.rewrite(drawing: model.drawing, page: model.page, correctedText: editedText,
                                                 synthesizer: synth, seed: seed)
        preview = result
        let area = model.drawing.bounds.union(result.drawing.bounds).insetBy(dx: -20, dy: -20)
        previewImage = InkRenderer.image(of: result.drawing, in: area)
    }

    // MARK: Highlighted text

    private var originalAttributed: AttributedString {
        let changed = WordDiff.changedOldIndexes(changes)
        var output = AttributedString()
        var index = 0
        for (lineNumber, line) in model.page.lines.enumerated() {
            if lineNumber > 0 { output += AttributedString("\n") }
            for (wordNumber, word) in line.words.enumerated() {
                if wordNumber > 0 { output += AttributedString(" ") }
                var piece = AttributedString(word.text)
                if changed.contains(index) {
                    piece.foregroundColor = .red
                    piece.strikethroughStyle = .single
                }
                output += piece
                index += 1
            }
        }
        return output
    }

    private var correctedAttributed: AttributedString {
        let changed = WordDiff.changedNewIndexes(changes)
        var output = AttributedString()
        var index = 0
        let lines = editedText.components(separatedBy: .newlines)
        for (lineNumber, line) in lines.enumerated() {
            if lineNumber > 0 { output += AttributedString("\n") }
            for (wordNumber, word) in WordDiff.words(in: line).enumerated() {
                if wordNumber > 0 { output += AttributedString(" ") }
                var piece = AttributedString(word)
                if changed.contains(index) {
                    piece.foregroundColor = .green
                    piece.font = .app(.body, weight: .bold)
                }
                output += piece
                index += 1
            }
        }
        return output
    }
}
