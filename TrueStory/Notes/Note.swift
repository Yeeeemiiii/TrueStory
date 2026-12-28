import Foundation
import PencilKit
import CryptoKit

/// One handwritten page in a notebook section.
struct Note: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var createdAt = Date()
    var updatedAt = Date()
    /// The ink, as PencilKit's own file format.
    var drawingData = Data()
    /// The latest approved text of this note.
    var text: String?
    /// "de", "en" or "mixed".
    var language: String?
    /// The ink before the last handwriting rewrite, so it can be undone.
    var previousDrawingData: Data?
    var correctionStatus: CorrectionStatus = .idle
    /// A correction made in the background, waiting for you to approve it.
    var proposal: CorrectionProposal?
    /// The notebook section this page belongs to.
    var sectionID: UUID?
    /// Position of the page in its section (smaller comes first).
    var order: Double?

    var drawing: PKDrawing {
        (try? PKDrawing(data: drawingData)) ?? PKDrawing()
    }

    static func fingerprint(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

enum CorrectionStatus: String, Codable {
    case idle
    /// The Mac mini wasn't reachable. TrueStory retries on its own.
    case waitingForServer
    /// A correction is ready for you to review.
    case readyToReview
}

/// A suggested correction that hasn't been approved yet.
struct CorrectionProposal: Codable, Equatable {
    var page: RecognizedPage
    var correctedText: String
    var language: String
    var createdAt = Date()
    /// Fingerprint of the ink it was made from. If you keep writing, it's outdated.
    var drawingFingerprint: String
}
