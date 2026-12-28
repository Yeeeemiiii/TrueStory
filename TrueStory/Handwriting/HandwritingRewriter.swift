import UIKit
import PencilKit

/// Replaces only the corrected words on the page with versions written in your own handwriting.
/// Words that didn't change keep your original ink. Words after a changed word on the same
/// line slide left or right so spacing stays natural.
enum HandwritingRewriter {
    struct Result {
        var drawing: PKDrawing
        /// Words that were rewritten in your handwriting.
        var rewrittenWords: [String]
        /// Corrected words that couldn't be written because letters are missing from your samples.
        var skippedWords: [String]
        var missingCharacters: Set<Character>
        var hasChanges: Bool { !rewrittenWords.isEmpty }
    }

    private enum Action {
        case keep
        case delete
        /// Replace this word (and the following words in `group` on the same line) with `text`.
        case replace(text: String, group: [Int])
        /// Part of a replacement that starts at an earlier word.
        case partOfReplacement
    }

    static func rewrite(drawing: PKDrawing, page: RecognizedPage, correctedText: String,
                        synthesizer: HandwritingSynthesizer, seed: UInt64) -> Result {
        var rng = SeededGenerator(seed: seed)
        let indexed = page.indexedWords
        let oldWords = indexed.map(\.word.text)
        let newWords = WordDiff.words(in: correctedText)
        let changes = WordDiff.changes(from: oldWords, to: newWords)
        var result = Result(drawing: drawing, rewrittenWords: [], skippedWords: [], missingCharacters: [])
        guard !changes.isEmpty, !indexed.isEmpty else { return result }

        let strokes = drawing.strokes
        let strokesOfWord = assign(strokes, to: indexed.map(\.word.rect))

        func inkRect(_ word: Int) -> CGRect {
            let rects = (strokesOfWord[word] ?? []).map { strokes[$0].renderBounds }
            return rects.reduce(CGRect.null) { $0.union($1) }.nonNullOr(indexed[word].word.rect)
        }

        func inkAndSize(for words: [Int]) -> (PKInk, CGSize) {
            let own = words.flatMap { strokesOfWord[$0] ?? [] }.map { strokes[$0] }
            let source = own.isEmpty ? strokes : own
            let ink = source.first?.ink ?? PKInk(.pen, color: .black)
            let sizes = source.flatMap { $0.path.map(\.size.width) }.sorted()
            let width = sizes.isEmpty ? 3 : sizes[sizes.count / 2]
            return (ink, CGSize(width: width, height: width))
        }

        // 1. Decide what happens to every original word.
        var actions = Array(repeating: Action.keep, count: oldWords.count)
        var insertAfter: [Int: String] = [:] // -1 = before the very first word
        for change in changes {
            let newText = newWords[change.new].joined(separator: " ")
            if change.old.isEmpty {
                let anchor = change.old.lowerBound - 1
                insertAfter[anchor] = [insertAfter[anchor], newText].compactMap { $0 }.joined(separator: " ")
                continue
            }
            let first = change.old.lowerBound
            let line = indexed[first].line
            let sameLine = change.old.filter { indexed[$0].line == line }
            if newText.isEmpty {
                for index in change.old { actions[index] = .delete }
            } else {
                actions[first] = .replace(text: newText, group: sameLine)
                for index in change.old where index != first {
                    actions[index] = sameLine.contains(index) ? .partOfReplacement : .delete
                }
            }
        }

        // 2. Walk each line left to right and build the new ink.
        var removed = Set<Int>()
        var shift: [Int: CGFloat] = [:]
        var added: [PKStroke] = []

        for lineIndex in page.lines.indices {
            let words = indexed.indices.filter { indexed[$0].line == lineIndex }
            guard !words.isEmpty else { continue }
            let scale = lineScale(words: words, oldWords: oldWords, inkRect: inkRect, synthesizer: synthesizer)
            let gap = 0.38 * GlyphLibrary.xHeight * scale
            var offset: CGFloat = 0

            func baseline(of word: Int) -> CGFloat {
                let rect = inkRect(word)
                if let extent = synthesizer.verticalExtent(of: oldWords[word]) {
                    return rect.maxY - extent.bottom * scale
                }
                return rect.maxY - 0.15 * rect.height
            }

            func write(_ text: String, left: CGFloat, baselineY: CGFloat, styleFrom styleWords: [Int]) -> CGFloat? {
                let (ink, size) = inkAndSize(for: styleWords)
                guard let placed = synthesizer.write(text, left: left, baseline: baselineY, scale: scale,
                                                     ink: ink, pointSize: size, using: &rng) else {
                    result.skippedWords.append(text)
                    result.missingCharacters.formUnion(synthesizer.missingCharacters(in: text))
                    return nil
                }
                added.append(contentsOf: placed.strokes)
                result.rewrittenWords.append(text)
                return placed.width
            }

            func move(_ wordList: [Int], by dx: CGFloat) {
                guard dx != 0 else { return }
                for word in wordList { for stroke in strokesOfWord[word] ?? [] { shift[stroke] = dx } }
            }

            if lineIndex == indexed[0].line, let text = insertAfter[-1], let first = words.first {
                let rect = inkRect(first)
                if let width = write(text, left: rect.minX, baselineY: baseline(of: first), styleFrom: [first]) {
                    offset += width + gap
                }
            }

            for word in words {
                switch actions[word] {
                case .keep:
                    move([word], by: offset)
                case .delete:
                    for stroke in strokesOfWord[word] ?? [] { removed.insert(stroke) }
                    offset -= inkRect(word).width + gap
                case .partOfReplacement:
                    break
                case .replace(let text, let group):
                    let union = group.map(inkRect).reduce(CGRect.null) { $0.union($1) }
                    if let width = write(text, left: union.minX + offset, baselineY: baseline(of: word), styleFrom: group) {
                        for member in group { for stroke in strokesOfWord[member] ?? [] { removed.insert(stroke) } }
                        offset += width - union.width
                    } else {
                        move(group, by: offset)
                    }
                }

                if let text = insertAfter[word] {
                    let left = inkRect(word).maxX + offset + gap
                    if let width = write(text, left: left, baselineY: baseline(of: word), styleFrom: [word]) {
                        offset += gap + width
                    }
                }
            }
        }

        // 3. Put it together: original strokes (moved where needed) plus the new ones.
        var newStrokes: [PKStroke] = []
        for (index, stroke) in strokes.enumerated() where !removed.contains(index) {
            var stroke = stroke
            if let dx = shift[index] {
                stroke.transform = stroke.transform.concatenating(CGAffineTransform(translationX: dx, y: 0))
            }
            newStrokes.append(stroke)
        }
        newStrokes.append(contentsOf: added)
        result.drawing = PKDrawing(strokes: newStrokes)
        return result
    }

    /// Finds which strokes belong to which recognized word.
    static func assign(_ strokes: [PKStroke], to wordRects: [CGRect]) -> [Int: [Int]] {
        var result: [Int: [Int]] = [:]
        let grown = wordRects.map { rect in
            // Generous above the word, so i-dots, umlaut dots and t-bars come along.
            CGRect(x: rect.minX - rect.height * 0.1, y: rect.minY - rect.height * 0.35,
                   width: rect.width + rect.height * 0.2, height: rect.height * 1.5)
        }
        for (strokeIndex, stroke) in strokes.enumerated() {
            let bounds = stroke.renderBounds
            let area = max(bounds.width * bounds.height, 1)
            var best: Int?
            var bestOverlap: CGFloat = 0
            for (wordIndex, rect) in grown.enumerated() {
                let overlap = bounds.intersection(rect)
                guard !overlap.isNull else { continue }
                let value = overlap.width * overlap.height
                if value > bestOverlap {
                    bestOverlap = value
                    best = wordIndex
                }
            }
            if let best, bestOverlap / area >= 0.3 {
                result[best, default: []].append(strokeIndex)
            }
        }
        return result
    }

    /// How big your writing is on this line: canvas points per handwriting unit.
    private static func lineScale(words: [Int], oldWords: [String], inkRect: (Int) -> CGRect,
                                  synthesizer: HandwritingSynthesizer) -> CGFloat {
        var scales: [CGFloat] = []
        for word in words {
            guard let extent = synthesizer.verticalExtent(of: oldWords[word]) else { continue }
            let rect = inkRect(word)
            guard rect.height > 2 else { continue }
            scales.append(rect.height / (extent.bottom - extent.top))
        }
        if !scales.isEmpty {
            scales.sort()
            return scales[scales.count / 2]
        }
        // No samples matched: guess from the word box height (roughly two x-heights).
        let heights = words.map { inkRect($0).height }.sorted()
        return max(heights[heights.count / 2] / 200, 0.05)
    }
}

private extension CGRect {
    func nonNullOr(_ fallback: CGRect) -> CGRect { isNull ? fallback : self }
}
