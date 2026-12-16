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
    /// For Yoruba memos: the memo itself is the reference recording for its text.
    var referenceAudio: URL?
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
        AppLanguage.from(code: code) ?? AppLanguage.detect(in: text) ?? .german
    }

    /// A Yoruba memo is practised as one piece, because the whole recording is its reference.
    static func pieces(for source: PracticeSource) -> [String] {
        if source.referenceAudio != nil {
            let whole = source.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return whole.isEmpty ? [] : [whole]
        }
        return sentences(from: source.text)
    }
}

/// Pronunciation practice: read your own memos or notes aloud, a sentence at a time, and see
/// which words sounded different from standard German or English. Everything runs on the iPad.
struct PracticeView: View {
    @EnvironmentObject private var notes: NoteStore
    @EnvironmentObject private var memos: MemoStore
    @EnvironmentObject private var references: YorubaReferenceStore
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
    // Yoruba: your own recordings are the reference, and tones are compared as pitch lines.
    @State private var memoReference: URL?
    @State private var memoReferenceText: String?
    @State private var toneResult: ToneComparison?
    @State private var isRecordingReference = false

    private let recordingURL = Storage.directory("Practice").appendingPathComponent("last-attempt.m4a")

    /// Opens with your own memo or note, or empty so you can choose one.
    init(source: PracticeSource? = nil) {
        let language: AppLanguage = source.map { item -> AppLanguage in item.language == .auto ? .german : item.language } ?? .german
        let sentences = source.map { PracticeText.pieces(for: $0) } ?? []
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
        _memoReference = State(initialValue: source?.referenceAudio)
        _memoReferenceText = State(initialValue: source?.referenceAudio == nil ? nil : sentences.first)
    }

    private var isYoruba: Bool { language == .yoruba }

    /// Your reference recording for the current text (Yoruba).
    private var referenceURL: URL? {
        if let memoReference, memoReferenceText == text { return memoReference }
        if let recording = references.recording(for: text) { return references.audioURL(for: recording) }
        return nil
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
                                    Text(AppLanguage.yoruba.label).tag(AppLanguage.yoruba)
                                }
                                .pickerStyle(.segmented)
                                .frame(maxWidth: 340)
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
                                        hearItSaid()
                                    } label: {
                                        Label("Hear it said", systemImage: "speaker.wave.2")
                                    }
                                    .disabled(text.isEmpty || (isYoruba && referenceURL == nil))
                                }
                                .buttonStyle(.bordered)
                                if isYoruba {
                                    yorubaReferenceRow
                                }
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
                            .disabled(text.isEmpty || isChecking || isRecordingReference || (isYoruba && referenceURL == nil))

                            if recorder.isRecording && !isRecordingReference {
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

                    if let toneResult {
                        toneResultView(toneResult)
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
                toneResult = nil
            }
        }
        .appStyle()
    }

    /// Pick your own memo or note (or a built-in sentence) to practise with.
    private var sourceMenu: some View {
        Menu {
            let spokenMemos = memos.memos.filter { !$0.text.isEmpty }
            Section("Your voice memos") {
                if spokenMemos.isEmpty {
                    Text("No memos with text yet")
                }
                ForEach(spokenMemos) { memo in
                    Button(memo.title) {
                        use(PracticeSource(title: memo.title, text: memo.text,
                                           language: PracticeText.language(of: memo.text, code: memo.localeID),
                                           referenceAudio: memo.isYoruba ? memos.audioURL(for: memo.id) : nil))
                    }
                }
            }
            let writtenNotes = notes.notes.filter { !$0.drawing.strokes.isEmpty || !($0.text ?? "").isEmpty }
            Section("Your notebook pages") {
                if writtenNotes.isEmpty {
                    Text("No notes with writing yet")
                }
                ForEach(writtenNotes) { note in
                    Button(notes.displayName(for: note)) {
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
        let pieces = PracticeText.pieces(for: source)
        guard !pieces.isEmpty else {
            errorMessage = "There's no text in “\(source.title)” to practise yet."
            return
        }
        errorMessage = nil
        sourceTitle = source.title
        language = source.language == .auto ? language : source.language
        memoReference = source.referenceAudio
        memoReferenceText = source.referenceAudio == nil ? nil : pieces.first
        sentences = pieces
        goToSentence(0)
    }

    /// Notes use their approved text, or else the handwriting is read on the spot.
    private func useNote(_ note: Note) async {
        if let text = note.text, !text.isEmpty {
            use(PracticeSource(title: notes.displayName(for: note), text: text, language: PracticeText.language(of: text, code: note.language)))
            return
        }
        isLoadingSource = true
        defer { isLoadingSource = false }
        do {
            let page = try await HandwritingRecognizer.recognize(note.drawing)
            use(PracticeSource(title: notes.displayName(for: note), text: page.text, language: PracticeText.language(of: page.text, code: nil)))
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
        toneResult = nil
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
            if isYoruba {
                await compareTones()
                return
            }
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
            toneResult = nil
            player.unload()
            try? FileManager.default.removeItem(at: recordingURL)
            do {
                try await recorder.start(to: recordingURL)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    // MARK: Yoruba

    private func hearItSaid() {
        if isYoruba {
            if let url = referenceURL { play(url) }
        } else {
            Speaker.shared.say(text, localeID: localeID)
        }
    }

    private func play(_ url: URL, from start: TimeInterval? = nil, to end: TimeInterval? = nil) {
        player.unload()
        player.load(url)
        if let start, let end {
            player.playSegment(from: start, to: end)
        } else {
            player.play(from: 0)
        }
    }

    /// Apple has no Yoruba voice, so you record the reference once and "Hear it said" plays it.
    @ViewBuilder
    private var yorubaReferenceRow: some View {
        HStack(spacing: 12) {
            if isRecordingReference {
                LevelMeter(level: recorder.level).frame(width: 120, height: 8)
                Text(timeString(recorder.elapsed)).monospacedDigit()
                Button {
                    Task { await toggleReferenceRecording() }
                } label: {
                    Label("Stop", systemImage: "stop.circle.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
            } else if referenceURL != nil {
                Label(memoReference != nil && memoReferenceText == text ? "Reference: this memo's recording" : "Reference: your recording",
                      systemImage: "checkmark.seal.fill")
                    .foregroundStyle(.green)
                Spacer()
                if memoReference == nil || memoReferenceText != text {
                    Button("Record again") { Task { await toggleReferenceRecording() } }
                        .buttonStyle(.bordered)
                        .disabled(recorder.isRecording)
                }
            } else {
                Label("Record how it should sound once. It becomes the reference for “Hear it said” and for comparing your tones.",
                      systemImage: "info.circle")
                    .font(.app(.footnote))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    Task { await toggleReferenceRecording() }
                } label: {
                    Label("Record reference", systemImage: "mic.badge.plus")
                }
                .buttonStyle(.borderedProminent)
                .disabled(recorder.isRecording || text.isEmpty)
            }
        }
    }

    private func toggleReferenceRecording() async {
        errorMessage = nil
        if recorder.isRecording {
            recorder.stop()
            isRecordingReference = false
            if references.saveDraft(for: text) == nil {
                errorMessage = "The reference recording couldn't be saved."
            }
        } else {
            toneResult = nil
            player.unload()
            try? FileManager.default.removeItem(at: references.draftURL)
            do {
                try await recorder.start(to: references.draftURL)
                isRecordingReference = true
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func compareTones() async {
        guard let referenceURL else {
            errorMessage = "Record a reference first."
            return
        }
        do {
            async let referenceTrack = PitchAnalyzer.track(of: referenceURL)
            async let attemptTrack = PitchAnalyzer.track(of: recordingURL)
            let (reference, attempt) = try await (referenceTrack, attemptTrack)
            guard attempt.hasVoice else {
                errorMessage = "No voice was heard in your attempt. Try again a little louder."
                return
            }
            toneResult = PitchAnalyzer.compare(reference: reference, attempt: attempt)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @ViewBuilder
    private func toneResultView(_ comparison: ToneComparison) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 14) {
                if let match = comparison.match {
                    Text("Tone shape match: \(Int((match * 100).rounded()))%")
                        .font(.app(.headline))
                } else {
                    Text("Not enough voice to compare. Try again, a little slower and louder.")
                        .font(.app(.headline))
                }
                ToneChart(comparison: comparison)
                    .frame(height: 240)
                HStack(spacing: 16) {
                    legend("Reference", .accentColor)
                    legend("You", .orange)
                    Spacer()
                    Button {
                        if let referenceURL { play(referenceURL) }
                    } label: {
                        Label("Reference", systemImage: "speaker.wave.2.fill")
                    }
                    .buttonStyle(.bordered)
                    Button {
                        play(recordingURL)
                    } label: {
                        Label("You", systemImage: "person.wave.2.fill")
                    }
                    .buttonStyle(.bordered)
                }
                .font(.app(.callout))
                Text("The lines show how your voice rises and falls. Where your orange line goes up or down differently from the reference, that tone sounded different. Listen to both and try again. The match is a rough guide, not a grade.")
                    .font(.app(.footnote))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            Text("3. How your tones compare")
        }
    }
}

/// Draws the reference and your attempt as two pitch lines, high tones at the top.
struct ToneChart: View {
    var comparison: ToneComparison
    private let range: Double = 8 // semitones above and below your usual pitch

    var body: some View {
        Canvas { context, size in
            let range = self.range
            let height = size.height
            let y: (Double) -> CGFloat = { semitones in
                let clamped = max(-range, min(range, semitones))
                return height * CGFloat(0.5 - clamped / (2 * range))
            }
            let guides: [(String, Double)] = [("High", 4), ("Mid", 0), ("Low", -4)]
            for (name, value) in guides {
                var path = Path()
                path.move(to: CGPoint(x: 44, y: y(value)))
                path.addLine(to: CGPoint(x: size.width, y: y(value)))
                context.stroke(path, with: .color(.secondary.opacity(0.35)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                context.draw(Text(name).font(.app(.caption)).foregroundStyle(.secondary),
                             at: CGPoint(x: 20, y: y(value)))
            }
            let lines: [([Double?], Color)] = [(comparison.reference, .accentColor), (comparison.attempt, .orange)]
            for (values, color) in lines where values.count > 1 {
                let width = size.width - 52
                var path = Path()
                var drawing = false
                for (index, value) in values.enumerated() {
                    guard let value else { drawing = false; continue }
                    let point = CGPoint(x: 48 + width * CGFloat(index) / CGFloat(values.count - 1), y: y(value))
                    if drawing { path.addLine(to: point) } else { path.move(to: point); drawing = true }
                }
                context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
            }
        }
    }
}
