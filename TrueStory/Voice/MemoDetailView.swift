import SwiftUI

/// A voice memo: tap any word to hear yourself say it. Words light up as the audio plays.
struct MemoDetailView: View {
    let memoID: UUID

    @EnvironmentObject private var memos: MemoStore
    @EnvironmentObject private var notes: NoteStore
    @EnvironmentObject private var references: YorubaReferenceStore
    @StateObject private var player = MemoPlayer()
    @State private var practiceSource: PracticeSource?

    private var memo: VoiceMemo? { memos.memo(id: memoID) }

    var body: some View {
        Group {
            if let memo {
                VStack(spacing: 0) {
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 16) {
                                header(memo)
                                transcript(memo)
                            }
                            .padding(24)
                            .frame(maxWidth: 800, alignment: .leading)
                            .frame(maxWidth: .infinity)
                        }
                        .onChange(of: currentWordIndex) { _, index in
                            guard player.isPlaying, let index else { return }
                            withAnimation { proxy.scrollTo(index, anchor: .center) }
                        }
                    }
                    Divider()
                    controls
                }
                .navigationTitle(titleBinding)
                .navigationBarTitleDisplayMode(.inline)
                .toolbarRole(.editor)
                .toolbar { toolbar(memo) }
                .onAppear { player.load(memos.audioURL(for: memoID)) }
                .onDisappear { player.pause() }
                .sheet(item: $practiceSource) { source in
                    PracticeView(source: source)
                        .environmentObject(notes)
                        .environmentObject(memos)
                        .environmentObject(references)
                }
            } else {
                ContentUnavailableView("Memo not found", systemImage: "waveform")
            }
        }
    }

    // MARK: Parts

    private func header(_ memo: VoiceMemo) -> some View {
        HStack(spacing: 12) {
            Label(memo.createdAt.formatted(date: .abbreviated, time: .shortened), systemImage: "calendar")
            Label(timeString(memo.duration), systemImage: "clock")
            if let localeID = memo.localeID {
                Label(AppLanguage.name(forCode: localeID), systemImage: "globe")
            }
            Spacer()
        }
        .font(.app(.callout))
        .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private func transcript(_ memo: VoiceMemo) -> some View {
        switch memo.status {
        case .notStarted:
            Text("Not transcribed yet. Use the Transcribe menu above.")
                .foregroundStyle(.secondary)
        case .transcribing:
            HStack(spacing: 10) {
                ProgressView()
                Text("Making the transcript on your iPad…")
            }
            .foregroundStyle(.secondary)
        case .failed:
            Label(memo.errorMessage ?? "Transcription failed.", systemImage: "exclamationmark.triangle")
                .foregroundStyle(.orange)
        case .typed:
            VStack(alignment: .leading, spacing: 10) {
                Text("Type what you said")
                    .font(.app(.headline))
                TextEditor(text: typedTextBinding)
                    .font(.app(.title3))
                    .frame(minHeight: 180)
                    .padding(8)
                    .scrollContentBackground(.hidden)
                    .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
                Label("Apple can't turn Yoruba speech into text yet, so your recording is kept as it is and you add the words. Tap Practise to use this recording as the reference for your tones.",
                      systemImage: "info.circle")
                    .font(.app(.footnote))
                    .foregroundStyle(.secondary)
            }
        case .done where memo.words.isEmpty:
            Text("No speech was found in this recording.")
                .foregroundStyle(.secondary)
        case .done:
            VStack(alignment: .leading, spacing: 12) {
                FlowLayout(spacing: 4, lineSpacing: 10) {
                    ForEach(Array(memo.words.enumerated()), id: \.offset) { index, word in
                        wordView(word, index: index, memo: memo)
                            .id(index)
                    }
                }
                if memo.words.contains(where: \.isUnclear) {
                    Label("Underlined words were hard for the iPad to understand. Long-press a word to hear the standard pronunciation.",
                          systemImage: "info.circle")
                        .font(.app(.footnote))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func wordView(_ word: TranscriptWord, index: Int, memo: VoiceMemo) -> some View {
        let isCurrent = index == currentWordIndex
        return Text(word.text)
            .font(.app(.title3))
            .padding(.horizontal, 3)
            .padding(.vertical, 1)
            .background(isCurrent ? Color.yellow.opacity(0.55) : Color.clear, in: RoundedRectangle(cornerRadius: 4))
            .overlay(alignment: .bottom) {
                if word.isUnclear {
                    Rectangle()
                        .fill(Color.orange)
                        .frame(height: 2)
                        .offset(y: 1)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                player.playSegment(from: word.start, to: word.end)
            }
            .contextMenu {
                Button {
                    player.play(from: word.start)
                } label: {
                    Label("Play from here", systemImage: "play")
                }
                Button {
                    Speaker.shared.say(word.text, localeID: memo.localeID ?? AppLanguage.german.rawValue)
                } label: {
                    Label("Hear the standard pronunciation", systemImage: "speaker.wave.2")
                }
                Button {
                    practiceSource = makePracticeSource(for: memo, startingAt: sentence(around: index, in: memo))
                } label: {
                    Label("Practise this sentence", systemImage: "mic.badge.plus")
                }
            }
    }

    private var controls: some View {
        HStack(spacing: 16) {
            Button {
                player.togglePlay()
            } label: {
                Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 44))
            }
            .buttonStyle(.plain)
            Text(timeString(player.currentTime)).monospacedDigit()
            Slider(value: Binding(get: { player.currentTime }, set: { player.seek(to: $0) }),
                   in: 0...max(player.duration, 0.1))
            Text(timeString(player.duration)).monospacedDigit()
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .background(.bar)
    }

    @ToolbarContentBuilder
    private func toolbar(_ memo: VoiceMemo) -> some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Menu {
                ForEach(AppLanguage.allCases) { language in
                    Button(language == .yoruba ? "Yorùbá (type it yourself)" : language.label) {
                        Task { await memos.transcribe(memoID, language: language) }
                    }
                }
            } label: {
                Label("Transcribe", systemImage: "text.bubble")
            }
            .disabled(memo.status == .transcribing)
            if !memo.text.isEmpty {
                Button {
                    practiceSource = makePracticeSource(for: memo, startingAt: nil)
                } label: {
                    Label("Practise", systemImage: "waveform.and.mic")
                }
                Button {
                    UIPasteboard.general.string = memo.text
                } label: {
                    Label("Copy text", systemImage: "doc.on.doc")
                }
            }
        }
    }

    // MARK: Helpers

    private func makePracticeSource(for memo: VoiceMemo, startingAt sentence: String?) -> PracticeSource {
        PracticeSource(title: memo.title, text: memo.text,
                       language: memo.language ?? PracticeText.language(of: memo.text, code: nil),
                       startSentence: sentence,
                       referenceAudio: memo.isYoruba ? memos.audioURL(for: memo.id) : nil)
    }

    private var typedTextBinding: Binding<String> {
        Binding(get: { memo?.typedText ?? "" }, set: { newText in memos.update(memoID) { $0.typedText = newText } })
    }

    private var titleBinding: Binding<String> {
        Binding(get: { memo?.title ?? "" }, set: { newTitle in memos.update(memoID) { $0.title = newTitle } })
    }

    /// The word being spoken right now.
    private var currentWordIndex: Int? {
        guard let words = memo?.words, !words.isEmpty, player.isPlaying || player.currentTime > 0 else { return nil }
        let time = player.currentTime
        var low = 0, high = words.count - 1, found: Int?
        while low <= high {
            let mid = (low + high) / 2
            if words[mid].start <= time {
                found = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        guard let found, time <= words[found].end + 0.3 else { return nil }
        return found
    }

    /// The sentence a word belongs to, for practising.
    private func sentence(around index: Int, in memo: VoiceMemo) -> String {
        let words = memo.words.map(\.text)
        func endsSentence(_ word: String) -> Bool { word.hasSuffix(".") || word.hasSuffix("?") || word.hasSuffix("!") }
        var start = index
        while start > 0 && !endsSentence(words[start - 1]) { start -= 1 }
        var end = index
        while end < words.count - 1 && !endsSentence(words[end]) { end += 1 }
        return words[start...end].joined(separator: " ")
    }
}
