import Foundation

/// Saves voice memos in Documents/Memos: the recording (.m4a) and its transcript (.json).
@MainActor
final class MemoStore: ObservableObject {
    @Published private(set) var memos: [VoiceMemo] = []

    private let directory = Storage.directory("Memos")

    init() {
        load()
        // A transcription that was interrupted when the app closed: mark it so you can retry.
        for memo in memos where memo.status == .transcribing {
            update(memo.id) {
                $0.status = .failed
                $0.errorMessage = "Transcription was interrupted. Tap Transcribe to try again."
            }
        }
    }

    func load() {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        memos = files
            .filter { $0.pathExtension == "json" }
            .compactMap { Storage.read(VoiceMemo.self, from: $0) }
            .sorted { $0.createdAt > $1.createdAt }
    }

    func memo(id: UUID) -> VoiceMemo? {
        memos.first { $0.id == id }
    }

    func audioURL(for id: UUID) -> URL {
        directory.appendingPathComponent("\(id.uuidString).m4a")
    }

    func save(_ memo: VoiceMemo) {
        Storage.write(memo, to: directory.appendingPathComponent("\(memo.id.uuidString).json"))
        if let index = memos.firstIndex(where: { $0.id == memo.id }) {
            memos[index] = memo
        } else {
            memos.insert(memo, at: 0)
        }
    }

    func update(_ id: UUID, _ change: (inout VoiceMemo) -> Void) {
        guard var memo = memo(id: id) else { return }
        change(&memo)
        save(memo)
    }

    func delete(_ id: UUID) {
        try? FileManager.default.removeItem(at: directory.appendingPathComponent("\(id.uuidString).json"))
        try? FileManager.default.removeItem(at: audioURL(for: id))
        memos.removeAll { $0.id == id }
    }

    /// Turns the recording into text, on the iPad.
    /// Marks a memo as Yoruba: kept as a recording, with text you type yourself.
    func markAsYoruba(_ id: UUID) {
        update(id) {
            $0.localeID = AppLanguage.yoruba.rawValue
            $0.words = []
            $0.status = .typed
            $0.errorMessage = nil
        }
    }

    func transcribe(_ id: UUID, language: AppLanguage) async {
        if language == .yoruba {
            markAsYoruba(id)
            return
        }
        update(id) {
            $0.status = .transcribing
            $0.errorMessage = nil
        }
        do {
            let transcript = try await Transcriber.transcribe(url: audioURL(for: id), language: language)
            update(id) {
                $0.words = transcript.words
                $0.localeID = transcript.localeID
                $0.status = .done
            }
        } catch {
            update(id) {
                $0.status = .failed
                $0.errorMessage = error.localizedDescription
            }
        }
    }
}
