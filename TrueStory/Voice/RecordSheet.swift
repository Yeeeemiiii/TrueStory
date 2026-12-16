import SwiftUI

/// Record a new voice memo.
struct RecordSheet: View {
    let onFinished: (UUID) -> Void

    @EnvironmentObject private var memos: MemoStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var recorder = AudioRecorder()
    @AppStorage(SettingsKeys.voiceLanguage) private var language: AppLanguage = .auto
    @State private var memoID = UUID()
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 32) {
                Picker("Language", selection: $language) {
                    ForEach(AppLanguage.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 420)
                .disabled(recorder.isRecording)

                Text(timeString(recorder.elapsed))
                    .font(.app(size: 56, weight: .light, relativeTo: .largeTitle).monospacedDigit())

                LevelMeter(level: recorder.level)
                    .frame(width: 260, height: 10)

                Button {
                    Task { await toggle() }
                } label: {
                    ZStack {
                        Circle().fill(Color.red.opacity(0.15)).frame(width: 120, height: 120)
                        if recorder.isRecording {
                            RoundedRectangle(cornerRadius: 8).fill(Color.red).frame(width: 44, height: 44)
                        } else {
                            Circle().fill(Color.red).frame(width: 80, height: 80)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(recorder.isRecording ? "Stop recording" : "Start recording")

                Text(recorder.isRecording
                     ? (language == .yoruba ? "Tap to stop. You can type what you said afterwards." : "Tap to stop. The transcript is made on your iPad.")
                     : "Tap to start recording")
                    .foregroundStyle(.secondary)

                if let errorMessage {
                    Text(errorMessage).foregroundStyle(.red).multilineTextAlignment(.center)
                }
            }
            .padding(40)
            .navigationTitle("New voice memo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if recorder.isRecording {
                            recorder.stop()
                            try? FileManager.default.removeItem(at: memos.audioURL(for: memoID))
                        }
                        dismiss()
                    }
                }
            }
            .interactiveDismissDisabled(recorder.isRecording)
        }
        .appStyle()
    }

    private func toggle() async {
        if recorder.isRecording {
            let duration = recorder.stop()
            let formatter = DateFormatter()
            formatter.dateStyle = .medium
            formatter.timeStyle = .short
            let memo = VoiceMemo(id: memoID, title: "Memo \(formatter.string(from: Date()))", duration: duration)
            memos.save(memo)
            let id = memoID
            let chosen = language
            if chosen == .yoruba {
                memos.markAsYoruba(id)
            } else {
                Task { await memos.transcribe(id, language: chosen) }
            }
            onFinished(id)
            dismiss()
        } else {
            do {
                errorMessage = nil
                try await recorder.start(to: memos.audioURL(for: memoID))
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

struct LevelMeter: View {
    var level: Float

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.2))
                Capsule().fill(Color.red.opacity(0.7))
                    .frame(width: proxy.size.width * CGFloat(level))
                    .animation(.linear(duration: 0.1), value: level)
            }
        }
    }
}

func timeString(_ seconds: TimeInterval) -> String {
    let total = Int(seconds.rounded(.down))
    return String(format: "%d:%02d", total / 60, total % 60)
}
