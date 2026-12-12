import SwiftUI

/// Pronunciation practice: read a sentence aloud and see which words sounded different
/// from standard German or English. Everything runs on the iPad.
struct PracticeView: View {
    @EnvironmentObject private var notes: NoteStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var recorder = AudioRecorder()
    @StateObject private var player = MemoPlayer()

    @State private var language: AppLanguage
    @State private var text: String
    @State private var isChecking = false
    @State private var result: PronunciationResult?
    @State private var selected: PronunciationResult.Item?
    @State private var errorMessage: String?

    private let recordingURL = Storage.directory("Practice").appendingPathComponent("last-attempt.m4a")

    init(initialText: String = "", initialLanguage: AppLanguage = .german) {
        let language: AppLanguage = initialLanguage == .auto ? .german : initialLanguage
        _language = State(initialValue: language)
        _text = State(initialValue: initialText.isEmpty ? (PronunciationChecker.practiceSentences[language]?.first ?? "") : initialText)
    }

    private var localeID: String { language.rawValue }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Picker("Language", selection: $language) {
                        Text(AppLanguage.german.label).tag(AppLanguage.german)
                        Text(AppLanguage.english.label).tag(AppLanguage.english)
                    }
                    .pickerStyle(.segmented)
                    .disabled(recorder.isRecording)

                    GroupBox {
                        TextField("Type or paste what you want to say", text: $text, axis: .vertical)
                            .font(.title3)
                            .lineLimit(2...6)
                        HStack {
                            Menu {
                                Section("Practice sentences") {
                                    ForEach(PronunciationChecker.practiceSentences[language] ?? [], id: \.self) { sentence in
                                        Button(sentence) { text = sentence; result = nil }
                                    }
                                }
                                let noteTexts = notes.notes.compactMap(\.text).filter { !$0.isEmpty }.prefix(10)
                                if !noteTexts.isEmpty {
                                    Section("From your notes") {
                                        ForEach(Array(noteTexts), id: \.self) { noteText in
                                            Button(String(noteText.prefix(60))) { text = noteText; result = nil }
                                        }
                                    }
                                }
                            } label: {
                                Label("Choose text", systemImage: "text.book.closed")
                            }
                            Spacer()
                            Button {
                                Speaker.shared.say(text, localeID: localeID)
                            } label: {
                                Label("Hear it said", systemImage: "speaker.wave.2")
                            }
                            .disabled(text.isEmpty)
                        }
                        .padding(.top, 6)
                    } label: {
                        Text("1. What you'll say")
                    }

                    GroupBox("2. Read it aloud") {
                        HStack(spacing: 20) {
                            Button {
                                Task { await toggleRecording() }
                            } label: {
                                Label(recorder.isRecording ? "Stop" : "Record",
                                      systemImage: recorder.isRecording ? "stop.circle.fill" : "mic.circle.fill")
                                    .font(.title2)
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
            .onChange(of: language) { _, newLanguage in
                result = nil
                if let first = PronunciationChecker.practiceSentences[newLanguage]?.first,
                   PronunciationChecker.practiceSentences.values.flatMap({ $0 }).contains(text) {
                    text = first
                }
            }
        }
    }

    @ViewBuilder
    private func resultView(_ result: PronunciationResult) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 14) {
                Text("\(result.clearCount) of \(result.items.count) words sounded standard")
                    .font(.headline)
                FlowLayout(spacing: 8, lineSpacing: 10) {
                    ForEach(result.items) { item in
                        Button {
                            selected = item
                        } label: {
                            Text(item.expected)
                                .font(.title3)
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
                .font(.caption)

                if let item = selected {
                    Divider()
                    detail(for: item)
                } else {
                    Text("Tap a word to compare your voice with the standard pronunciation.")
                        .foregroundStyle(.secondary)
                }

                Text("This is based on what the iPad's speech recognition understood, so it catches words that sound clearly different, not every small accent detail.")
                    .font(.footnote)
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
