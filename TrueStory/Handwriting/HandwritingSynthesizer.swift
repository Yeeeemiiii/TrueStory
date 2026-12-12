import UIKit
import PencilKit

/// A small, seedable random number generator, so a preview and the final rewrite look the same.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed == 0 ? 0x9E3779B97F4A7C15 : seed
    }

    mutating func next() -> UInt64 {
        // SplitMix64
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

/// Builds words out of your own letter samples, with small natural variations
/// so the same letter never looks exactly stamped twice.
struct HandwritingSynthesizer {
    /// A stroke in normalized units (baseline y = 0, x-height = 100).
    struct UnitStroke {
        var points: [PKStrokePoint]
    }

    struct Placed {
        var strokes: [PKStroke]
        var width: CGFloat
    }

    private let glyphs: [Character: [PKDrawing]]

    init(library: GlyphLibrary) {
        var glyphs: [Character: [PKDrawing]] = [:]
        for character in GlyphLibrary.allCharacters {
            let drawings = library.drawings(for: character).filter { !$0.strokes.isEmpty }
            if !drawings.isEmpty { glyphs[character] = drawings }
        }
        self.glyphs = glyphs
    }

    var isEmpty: Bool { glyphs.isEmpty }

    // MARK: Which samples to use for a character

    private enum Source {
        case samples([PKDrawing], addDots: Bool)
    }

    private static let umlautBase: [Character: Character] = ["ä": "a", "ö": "o", "ü": "u", "Ä": "A", "Ö": "O", "Ü": "U"]

    private func source(for character: Character) -> Source? {
        if let samples = glyphs[character] { return .samples(samples, addDots: false) }
        // No sample for ä/ö/ü? Use the plain letter plus two dots.
        if let base = Self.umlautBase[character] {
            if let samples = glyphs[base] ?? glyphs[Character(base.lowercased())] {
                return .samples(samples, addDots: true)
            }
        }
        // No capital yet? Borrow the small letter for now.
        let lower = Character(character.lowercased())
        if lower != character, let samples = glyphs[lower] { return .samples(samples, addDots: false) }
        // Curly quotes and dashes from the AI: use the plain versions.
        let plain: [Character: Character] = ["’": "'", "‘": "'", "“": "\"", "”": "\"", "„": "\"", "–": "-", "—": "-"]
        if let simple = plain[character], let samples = glyphs[simple] { return .samples(samples, addDots: false) }
        return nil
    }

    func missingCharacters(in text: String) -> Set<Character> {
        Set(text.filter { !$0.isWhitespace && source(for: $0) == nil })
    }

    func canWrite(_ text: String) -> Bool {
        missingCharacters(in: text).isEmpty
    }

    // MARK: Measuring

    private static func bounds(of drawing: PKDrawing) -> CGRect {
        var rect = CGRect.null
        for stroke in drawing.strokes {
            for point in stroke.path {
                let p = point.location.applying(stroke.transform)
                rect = rect.union(CGRect(x: p.x, y: p.y, width: 0, height: 0))
            }
        }
        return rect.isNull ? .zero : rect
    }

    /// The natural top and bottom of a text in units (top is negative, above the baseline).
    /// Uses whichever characters have samples; nil if none do.
    func verticalExtent(of text: String) -> (top: CGFloat, bottom: CGFloat)? {
        var top: CGFloat = .greatestFiniteMagnitude
        var bottom: CGFloat = -.greatestFiniteMagnitude
        var found = false
        for character in text where !character.isWhitespace {
            guard case .samples(let samples, let addDots)? = source(for: character) else { continue }
            let rects = samples.map(Self.bounds)
            let avgTop = rects.map(\.minY).reduce(0, +) / CGFloat(rects.count)
            let avgBottom = rects.map(\.maxY).reduce(0, +) / CGFloat(rects.count)
            top = min(top, addDots ? min(avgTop, -140) : avgTop)
            bottom = max(bottom, avgBottom)
            found = true
        }
        guard found, bottom - top > 10 else { return nil }
        return (top, bottom)
    }

    // MARK: Composing

    /// Lays out a text in units with baseline y = 0, starting at x = 0. Nil if a character is missing.
    func compose<G: RandomNumberGenerator>(_ text: String, using rng: inout G) -> [UnitStroke]? {
        var cursor: CGFloat = 0
        var output: [UnitStroke] = []

        for character in text {
            if character.isWhitespace {
                cursor += 45
                continue
            }
            guard case .samples(let samples, let addDots)? = source(for: character) else { return nil }
            let sample = samples.randomElement(using: &rng)!
            let box = Self.bounds(of: sample)

            // Small natural variation per letter.
            let scale = 1 + CGFloat.random(in: -0.045...0.045, using: &rng)
            let rotation = CGFloat.random(in: -0.035...0.035, using: &rng)
            let lift = CGFloat.random(in: -3...3, using: &rng)
            let pivot = CGPoint(x: box.midX, y: -50)
            let cosR = cos(rotation), sinR = sin(rotation)
            let shiftX = cursor - box.minX * scale

            func place(_ p: CGPoint) -> CGPoint {
                let dx = (p.x - pivot.x) * scale
                let dy = (p.y - pivot.y) * scale
                return CGPoint(x: pivot.x + dx * cosR - dy * sinR + shiftX,
                               y: pivot.y + dx * sinR + dy * cosR + lift)
            }

            for stroke in sample.strokes {
                let phase = CGFloat.random(in: 0...(2 * .pi), using: &rng)
                let wobble: CGFloat = 1.0
                let points = stroke.path.enumerated().map { index, point -> PKStrokePoint in
                    var p = place(point.location.applying(stroke.transform))
                    p.x += sin(phase + CGFloat(index) * 0.35) * wobble
                    p.y += cos(phase * 1.3 + CGFloat(index) * 0.29) * wobble
                    return PKStrokePoint(location: p, timeOffset: point.timeOffset, size: point.size,
                                         opacity: point.opacity, force: point.force,
                                         azimuth: point.azimuth, altitude: point.altitude)
                }
                output.append(UnitStroke(points: points))
            }

            if addDots {
                let dotY = CGFloat(-135) + lift
                for fraction in [0.3, 0.72] {
                    let x = shiftX + (box.minX + box.width * CGFloat(fraction)) * scale
                    let start = CGPoint(x: x + .random(in: -2...2, using: &rng), y: dotY + .random(in: -3...3, using: &rng))
                    let end = CGPoint(x: start.x + 2.5, y: start.y + 2)
                    let points = [start, end].enumerated().map { index, location in
                        PKStrokePoint(location: location, timeOffset: Double(index) * 0.02, size: CGSize(width: 3, height: 3),
                                      opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
                    }
                    output.append(UnitStroke(points: points))
                }
            }

            cursor += box.width * scale + CGFloat.random(in: 13...21, using: &rng)
        }
        return output
    }

    /// Writes a text onto the page.
    /// - Parameters:
    ///   - left: x position of the first letter, in canvas points.
    ///   - baseline: y position of the baseline, in canvas points.
    ///   - scale: canvas points per unit (x-height 100 units).
    ///   - ink: the pen to use (taken from your original word so it matches).
    ///   - pointSize: the pen thickness (also taken from your original word).
    func write<G: RandomNumberGenerator>(_ text: String, left: CGFloat, baseline: CGFloat, scale: CGFloat,
                                         ink: PKInk, pointSize: CGSize, using rng: inout G) -> Placed? {
        guard let unitStrokes = compose(text, using: &rng), !unitStrokes.isEmpty else { return nil }
        let minX = unitStrokes.flatMap(\.points).map(\.location.x).min() ?? 0
        let maxX = unitStrokes.flatMap(\.points).map(\.location.x).max() ?? 0

        let strokes = unitStrokes.map { unit -> PKStroke in
            let points = unit.points.map { point in
                PKStrokePoint(location: CGPoint(x: left + (point.location.x - minX) * scale,
                                                y: baseline + point.location.y * scale),
                              timeOffset: point.timeOffset, size: pointSize,
                              opacity: point.opacity, force: point.force,
                              azimuth: point.azimuth, altitude: point.altitude)
            }
            return PKStroke(ink: ink, path: PKStrokePath(controlPoints: points, creationDate: Date()), transform: .identity, mask: nil)
        }
        return Placed(strokes: strokes, width: (maxX - minX) * scale)
    }
}
