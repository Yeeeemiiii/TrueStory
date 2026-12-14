import SwiftUI
import NaturalLanguage

/// Where the practice text comes from.
struct PracticeSource: Identifiable, Equatable {
    let id = UUID()
    var title: String
    var text: String
    var language: AppLanguage
    /// Start at the sentence containing this text, if given.
    var startSentence: String?
}

/// Splits a memo transcript or note into short pieces to read aloud.
enum PracticeText {
    static func sentences(from text: String) -> [String] {
        let tokenizer = NLTokenizer(unit: .sentence)
        let cleaned = text.replacingOccurrences(of: "\n", with: " ")
        tokenizer.string = cleaned
        var sentences: [String] = []
        tokenizer.enumerateTokens(in: cleaned.startIndex..<cleaned.endIndex) { range, _ in
            let sentence = cleaned[range].trimmingCharacters(in: .whitespacesAndNewlines)
            if !sentence.isEmpty { sentences.append(sentence) }
            return true
        }
        // Speech without punctuation can come out as one huge "sentence": cut it into bites.
        return sentences.flatMap { sentence -> [String] in
            let words = WordDiff.words(in: sentence)
            guard words.count > 20 else { return [sentence] }
            return stride(from: 0, to: words.count, by: 12).map { start in
                words[start..<min(start + 12, words.count)].joined(separator: " ")
            }
        }
    }

    /// Deutsch or English for a text, detected on the iPad.
    static func language(of text: String, code: String?) -> AppLanguage {
        let detected = code ?? HandwritingRecognizer.detectLanguage(text)
        return (detected ?? "de").lowercased().hasPrefix("en") ? .english : .german
    }
}

/// Pronunciation practice: read your own memos or notes aloud, a sentence at a time, and see
/// which words sounded different from standard German or English. Everything runs on the iPad.
struct PracticeView: View {
    @EnvironmentObject private var notes: NoteStore
    @EnvironmentObject private var memos: MemoStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var recorder = AudioRecorder()
    @StateObject private var player = MemoPlayer()

    @State private var language: AppLanguage
    @State private var sourceTitle: String?
    @State private var sentences: [String]
    @State private var sentenceIndex: Int
    @State private var text: String
    @State private var isLoadingSource = false
    @State private var isChecking = false
    @State private var result: PronunciationResult?
    @State private var selected: PronunciationResult.Item?
    @State private var errorMessage: String?

    private let recordingURL = Storage.directory("Practice").appendingPathComponent("last-attempt.m4a")

    /// Opens with your own memo or note, or empty so you can choose one.
    init(source: PracticeSource? = nil) {
        let language: AppLanguage = source.map { item -> AppLanguage in item.language == .auto ? .german : item.language } ?? .german
        let sentences = source.map { PracticeText.sentences(from: $0.text) } ?? []
        var index = 0
        if let start = source?.startSentence,
           let found = sentences.firstIndex(where: { $0.contains(start) || start.contains($0) }) {
            index = found
        }
        _language = State(initialValue: language)
        _sourceTitle = State(initialValue: source?.title)
        _sentences = State(initialValue: sentences)
        _sentenceIndex = State(initialValue: index)
        _text = State(initialValue: sentences.isEmpty ? "" : sentences[index])
    }

    private var localeID: String { language.rawValue }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    GroupBox {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                sourceMenu
                                if isLoadingSource {
                                    ProgressView()
                                    Text("Reading your handwriting…").foregroundStyle(.secondary)
                                }
                                Spacer()
                                Picker("Language", selection: $language) {
                                    Text(AppLanguage.german.label).tag(AppLanguage.german)
                                    Text(AppLanguage.english.label).tag(AppLanguage.english)
                                }
                                .pickerStyle(.segmented)
                                .frame(maxWidth: 260)
                                .disabled(recorder.isRecording)
                            }

                            if sentences.isEmpty && text.isEmpty {
                                Text("Choose one of your voice memos or notes above. TrueStory splits it into sentences so you can practise them one by one.")
                                    .foregroundStyle(.secondary)
                            } else {
                                TextField("What you'll say", text: $text, axis: .vertical)
                                    .font(.app(.title3))
                                    .lineLimit(1...6)
                                HStack {
                                    if sentences.count > 1 {
                                        Button {
                                            goToSentence(sentenceIndex - 1)
                                        } label: {
                                            Label("Previous", systemImage: "chevron.left")
                                        }
                                        .disabled(sentenceIndex == 0 || recorder.isRecording)
                                        Text("Sentence \(sentenceIndex + 1) of \(sentences.count)")
                                            .monospacedDigit()
                                            .foregroundStyle(.secondary)
                                        Button {
                                            goToSentence(sentenceIndex + 1)
                                        } label: {
                                            Label("Next", systemImage: "chevron.right")
                                                .labelStyle(.titleAndIcon)
                                        }
                                        .disabled(sentenceIndex >= sentences.count - 1 || recorder.isRecording)
                                    }
                                    Spacer()
                                    Button {
                                        Speaker.shared.say(text, localeID: localeID)
                                    } label: {
                                        Label("Hear it said", systemImage: "speaker.wave.2")
                                    }
                                    .disabled(text.isEmpty)
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                    } label: {
                        Text(sourceTitle.map { "1. What you'll say · \($0)" } ?? "1. What you'll say")
                            .lineLimit(1)
                    }

                    GroupBox("2. Read it aloud") {
                        HStack(spacing: 20) {
                            Button {
                                Task { await toggleRecording() }
                            } label: {
                                Label(recorder.isRecording ? "Stop" : "Record",
                                      systemImage: recorder.isRecording ? "stop.circle.fill" : "mic.circle.fill")
                                    .font(.app(.title2))
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.red)
                            .disabled(text.isEmpty || isChecking)

                            if recorder.isRecording {
                                LevelMeter(level: recorder.level).frame(width: 160, height: 8)
                                Text(timeString(recorder.elapsed)).monospacedDigit()
                            } else if isChecking {
                                ProgressView()
                                Text("Listening back…").foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if let errorMessage {
                        Text(errorMessage).foregroundStyle(.red)
                    }

                    if let result {
                        resultView(result)
                        if sentenceIndex < sentences.count - 1 {
                            Button {
                                goToSentence(sentenceIndex + 1)
                            } label: {
                                Label("Next sentence", systemImage: "arrow.right.circle.fill")
                                    .font(.app(.title3))
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                }
                .padding(24)
            }
            .navigationTitle("Pronunciation practice")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        if recorder.isRecording { recorder.stop() }
                        dismiss()
                    }
                }
            }
            .onChange(of: language) { _, _ in
                result = nil
                selected = nil
            }
        }
        .appStyle()
    }

    /// Pick your own memo or note (or a built-in sentence) to practise with.
    private var sourceMenu: some View {
        Menu {
            let spokenMemos = memos.memos.filter { !$0.words.isEmpty }
            Section("Your voice memos") {
                if spokenMemos.isEmpty {
                    Text("No transcribed memos yet")
                }
                ForEach(spokenMemos) { memo in
                    Button(memo.title) {
                        use(PracticeSource(title: memo.title, text: memo.transcript,
                                           language: PracticeText.language(of: memo.transcript, code: memo.localeID)))
                    }
                }
            }
            let writtenNotes = notes.notes.filter { !$0.drawing.strokes.isEmpty || !($0.text ?? "").isEmpty }
            Section("Your notes") {
                if writtenNotes.isEmpty {
                    Text("No notes with writing yet")
                }
                ForEach(writtenNotes) { note in
                    Button(note.title) {
                        Task { await useNote(note) }
                    }
                }
            }
            Section("Practice sentences") {
                ForEach(PronunciationChecker.practiceSentences[language] ?? [], id: \.self) { sentence in
                    Button(sentence) {
                        use(PracticeSource(title: "Practice sentence", text: sentence, language: language))
                    }
                }
            }
        } label: {
            Label(sourceTitle == nil ? "Choose a memo or note" : "Change", systemImage: "text.book.closed")
        }
        .buttonStyle(.borderedProminent)
        .disabled(recorder.isRecording || isLoadingSource)
    }

    private func use(_ source: PracticeSource) {
        let pieces = PracticeText.sentences(from: source.text)
        guard !pieces.isEmpty else {
            errorMessage = "There's no text in “\(source.title)” to practise yet."
            return
        }
        errorMessage = nil
        sourceTitle = source.title
        language = source.language == .auto ? language : source.language
        sentences = pieces
        goToSentence(0)
    }

    /// Notes use their approved text, or else the handwriting is read on the spot.
    private func useNote(_ note: Note) async {
        if let text = note.text, !text.isEmpty {
            use(PracticeSource(title: note.title, text: text, language: PracticeText.language(of: text, code: note.language)))
            return
        }
        isLoadingSource = true
        defer { isLoadingSource = false }
        do {
            let page = try await HandwritingRecognizer.recognize(note.drawing)
            use(PracticeSource(title: note.title, text: page.text, language: PracticeText.language(of: page.text, code: nil)))
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func goToSentence(_ index: Int) {
        guard !sentences.isEmpty else { return }
        sentenceIndex = min(max(index, 0), sentences.count - 1)
        text = sentences[sentenceIndex]
        result = nil
        selected = nil
    }

    @ViewBuilder
    private func resultView(_ result: PronunciationResult) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 14) {
                Text("\(result.clearCount) of \(result.items.count) words sounded standard")
                    .font(.app(.headline))
                FlowLayout(spacing: 8, lineSpacing: 10) {
                    ForEach(result.items) { item in
                        Button {
                            selected = item
                        } label: {
                            Text(item.expected)
                                .font(.app(.title3))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(color(for: item.verdict).opacity(0.2), in: Capsule())
                                .overlay(Capsule().stroke(selected?.id == item.id ? color(for: item.verdict) : .clear, lineWidth: 2))
                        }
                        .buttonStyle(.plain)
                    }
                }
                HStack(spacing: 16) {
                    legend("Standard", .green)
                    legend("A bit unclear", .yellow)
                    legend("Sounded different", .orange)
                    legend("Not heard", .red)
                }
                .font(.app(.caption))

                if let item = selected {
                    Divider()
                    detail(for: item)
                } else {
                    Text("Tap a word to compare your voice with the standard pronunciation.")
                        .foregroundStyle(.secondary)
                }

                Text("This is based on what the iPad's speech recognition understood, so it catches words that sound clearly different, not every small accent detail.")
                    .font(.app(.footnote))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            Text("3. How it sounded")
        }
    }

    @ViewBuilder
    private func detail(for item: PronunciationResult.Item) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            switch item.verdict {
            case .clear:
                Text("“\(item.expected)” was understood clearly.")
            case .unclear:
                Text("“\(item.expected)” was understood, but the iPad wasn't sure. Compare the two below.")
            case .different:
                Text("You meant “\(item.expected)”, but it sounded like “\(item.heard?.text ?? "")”.")
            case .missed:
                Text("“\(item.expected)” wasn't heard. It may have been too quiet, skipped, or very different.")
            }
            HStack(spacing: 12) {
                Button {
                    Speaker.shared.say(item.expected, localeID: localeID)
                } label: {
                    Label("Standard", systemImage: "speaker.wave.2.fill")
                }
                .buttonStyle(.bordered)
                if let heard = item.heard {
                    Button {
                        player.load(recordingURL)
                        player.playSegment(from: heard.start, to: heard.end)
                    } label: {
                        Label("You", systemImage: "person.wave.2.fill")
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
    }

    private func legend(_ title: String, _ color: Color) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(title)
        }
    }

    private func color(for verdict: PronunciationResult.Verdict) -> Color {
        switch verdict {
        case .clear: return .green
        case .unclear: return .yellow
        case .different: return .orange
        case .missed: return .red
        }
    }

    private func toggleRecording() async {
        errorMessage = nil
        if recorder.isRecording {
            recorder.stop()
            isChecking = true
            defer { isChecking = false }
            do {
                let transcript = try await Transcriber.transcribe(url: recordingURL, language: language)
                result = PronunciationChecker.compare(expected: text, heard: transcript.words)
                selected = result?.items.first { $0.verdict != .clear }
            } catch {
                errorMessage = error.localizedDescription
            }
        } else {
            result = nil
            selected = nil
            player.unload()
            try? FileManager.default.removeItem(at: recordingURL)
            do {
                try await recorder.start(to: recordingURL)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
