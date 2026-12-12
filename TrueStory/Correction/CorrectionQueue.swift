import Foundation

/// Retries corrections for notes that were checked while the Mac mini was away.
/// The result is only a suggestion: it waits in the note until you approve it.
@MainActor
enum CorrectionQueue {
    private static var isRunning = false

    static func processPending(in store: NoteStore) async {
        guard !isRunning else { return }
        isRunning = true
        defer { isRunning = false }

        let waiting = store.notes.filter { $0.correctionStatus == .waitingForServer }
        guard !waiting.isEmpty, let service = try? CorrectionServiceFactory.current() else { return }

        for note in waiting {
            do {
                let drawing = note.drawing
                let page = try await HandwritingRecognizer.recognize(drawing)
                if page.isEmpty {
                    store.update(note.id, touch: false) { $0.correctionStatus = .idle }
                    continue
                }
                let result = try await service.correct(page.text)
                let proposal = CorrectionProposal(
                    page: page,
                    correctedText: result.correctedText,
                    language: result.language,
                    drawingFingerprint: Note.fingerprint(of: note.drawingData)
                )
                store.update(note.id, touch: false) {
                    $0.proposal = proposal
                    $0.correctionStatus = .readyToReview
                }
            } catch let error as CorrectionError where error.isUnreachable {
                return // Still away. Try again later.
            } catch {
                print("TrueStory: background correction failed: \(error)")
            }
        }
    }
}
