import UIKit
import PencilKit
import Vision
import NaturalLanguage

/// A recognized word and where it sits on the page (in canvas coordinates).
struct RecognizedWord: Codable, Equatable {
    var text: String
    var rect: CGRect
}

/// One line of handwriting, words in reading order.
struct RecognizedLine: Codable, Equatable {
    var words: [RecognizedWord]
}

struct RecognizedPage: Codable, Equatable {
    var lines: [RecognizedLine]

    var isEmpty: Bool { lines.allSatisfy { $0.words.isEmpty } }

    var text: String {
        lines.map { $0.words.map(\.text).joined(separator: " ") }.joined(separator: "\n")
    }

    /// All words, in reading order, each with the line it belongs to.
    var indexedWords: [(line: Int, word: RecognizedWord)] {
        lines.enumerated().flatMap { lineIndex, line in line.words.map { (lineIndex, $0) } }
    }
}

enum RecognitionError: LocalizedError {
    case renderFailed

    var errorDescription: String? {
        "TrueStory couldn't read the page. Please try again."
    }
}

/// Reads handwriting with Apple's on-device Vision text recognizer (English + German).
enum HandwritingRecognizer {
    static func recognize(_ drawing: PKDrawing) async throws -> RecognizedPage {
        guard !drawing.strokes.isEmpty else { return RecognizedPage(lines: []) }
        let area = drawing.bounds.insetBy(dx: -40, dy: -40)
        let image = await render(drawing, area: area)
        guard let cgImage = image?.cgImage else { throw RecognitionError.renderFailed }

        return try await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["de-DE", "en-US"]
            request.automaticallyDetectsLanguage = true
            // Off on purpose: Vision's own autocorrect would quietly "fix" spelling mistakes,
            // and then we could never find and rewrite them. The AI step does the fixing.
            request.usesLanguageCorrection = false

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            try handler.perform([request])
            let observations = request.results ?? []
            return HandwritingRecognizer.makePage(from: observations, area: area)
        }.value
    }

    /// Detects whether a text is German or English, on the device.
    static func detectLanguage(_ text: String) -> String? {
        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = [.german, .english]
        recognizer.processString(text)
        return recognizer.dominantLanguage?.rawValue
    }

    @MainActor
    private static func render(_ drawing: PKDrawing, area: CGRect) -> UIImage? {
        let scale: CGFloat = 2
        var ink: UIImage?
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            ink = drawing.image(from: area, scale: scale)
        }
        guard let ink else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        return UIGraphicsImageRenderer(size: area.size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: area.size))
            ink.draw(at: .zero)
        }
    }

    private static func makePage(from observations: [VNRecognizedTextObservation], area: CGRect) -> RecognizedPage {
        func toCanvas(_ box: CGRect) -> CGRect {
            // Vision uses 0...1 coordinates with the origin at the bottom left.
            CGRect(x: area.minX + box.minX * area.width,
                   y: area.minY + (1 - box.maxY) * area.height,
                   width: box.width * area.width,
                   height: box.height * area.height)
        }

        var lines: [RecognizedLine] = []
        for observation in observations {
            guard let candidate = observation.topCandidates(1).first else { continue }
            let string = candidate.string
            let lineRect = toCanvas(observation.boundingBox)
            var words: [RecognizedWord] = []
            var index = string.startIndex
            while index < string.endIndex {
                while index < string.endIndex, string[index].isWhitespace { index = string.index(after: index) }
                guard index < string.endIndex else { break }
                let start = index
                while index < string.endIndex, !string[index].isWhitespace { index = string.index(after: index) }
                let range = start..<index
                let rect: CGRect
                if let box = try? candidate.boundingBox(for: range)?.boundingBox {
                    rect = toCanvas(box)
                } else {
                    rect = lineRect
                }
                words.append(RecognizedWord(text: String(string[range]), rect: rect))
            }
            if !words.isEmpty { lines.append(RecognizedLine(words: words)) }
        }

        // Reading order: top to bottom, then left to right.
        lines.sort { a, b in
            let ay = a.words.map(\.rect.midY).min() ?? 0
            let by = b.words.map(\.rect.midY).min() ?? 0
            if abs(ay - by) > 12 { return ay < by }
            return (a.words.first?.rect.minX ?? 0) < (b.words.first?.rect.minX ?? 0)
        }
        return RecognizedPage(lines: lines)
    }
}
