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

    /// What to draw for one character: a letter sample plus any marks added above or below.
    private struct Resolved {
        var samples: [PKDrawing]
        var umlautDots = false
        var dotBelow = false
        var tones: [Unicode.Scalar] = []
    }

    private static let umlautBase: [Character: Character] = ["ä": "a", "ö": "o", "ü": "u", "Ä": "A", "Ö": "O", "Ü": "U"]
    private static let toneScalars: Set<Unicode.Scalar> = ["\u{0300}", "\u{0301}", "\u{0304}"]
    private static let dotBelowScalar: Unicode.Scalar = "\u{0323}"

    /// Finds samples for a character. Yoruba tone marks (à á ā, ẹ́ ọ̀ ń …) are split off and
    /// drawn from your tone-mark samples on top of the letter.
    private func resolve(_ character: Character) -> Resolved? {
        if let samples = glyphs[character] { return Resolved(samples: samples) }
        let scalars = Array(String(character).decomposedStringWithCanonicalMapping.unicodeScalars)
        guard let base = scalars.first else { return nil }
        let marks = scalars.dropFirst()
        let tones = marks.filter { Self.toneScalars.contains($0) }
        guard !tones.isEmpty else { return resolveLetter(character) }
        var core = String.UnicodeScalarView()
        core.append(base)
        core.append(contentsOf: marks.filter { !Self.toneScalars.contains($0) })
        let coreString = String(core).precomposedStringWithCanonicalMapping
        guard coreString.count == 1, var resolved = resolveLetter(Character(coreString)) else { return nil }
        resolved.tones = Array(tones)
        return resolved
    }

    private func resolveLetter(_ character: Character) -> Resolved? {
        if let samples = glyphs[character] { return Resolved(samples: samples) }
        // No sample for ä/ö/ü? Use the plain letter plus two dots.
        if let base = Self.umlautBase[character],
           let samples = glyphs[base] ?? glyphs[Character(base.lowercased())] {
            return Resolved(samples: samples, umlautDots: true)
        }
        // No sample for ẹ/ọ/ṣ? Use the plain letter plus a dot below.
        let scalars = Array(String(character).decomposedStringWithCanonicalMapping.unicodeScalars)
        if scalars.count == 2, scalars[1] == Self.dotBelowScalar {
            let base = Character(scalars[0])
            if let samples = glyphs[base] ?? glyphs[Character(base.lowercased())] {
                return Resolved(samples: samples, dotBelow: true)
            }
        }
        // No capital yet? Borrow the small letter for now.
        let lowerString = character.lowercased()
        if lowerString.count == 1 {
            let lower = Character(lowerString)
            if lower != character, let resolved = resolveLetter(lower) { return resolved }
        }
        // Curly quotes and dashes from the AI: use the plain versions.
        let plain: [Character: Character] = ["’": "'", "‘": "'", "“": "\"", "”": "\"", "„": "\"", "–": "-", "—": "-"]
        if let simple = plain[character], let samples = glyphs[simple] { return Resolved(samples: samples) }
        return nil
    }

    func missingCharacters(in text: String) -> Set<Character> {
        Set(text.filter { !$0.isWhitespace && resolve($0) == nil })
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
            guard let resolved = resolve(character) else { continue }
            let rects = resolved.samples.map(Self.bounds)
            var charTop = rects.map(\.minY).reduce(0, +) / CGFloat(rects.count)
            var charBottom = rects.map(\.maxY).reduce(0, +) / CGFloat(rects.count)
            if resolved.umlautDots { charTop = min(charTop, -140) }
            if !resolved.tones.isEmpty { charTop = min(charTop, -100) - 55 }
            if resolved.dotBelow { charBottom = max(charBottom, 30) }
            top = min(top, charTop)
            bottom = max(bottom, charBottom)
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
            guard let resolved = resolve(character) else { return nil }
            let sample = resolved.samples.randomElement(using: &rng)!
            let box = Self.bounds(of: sample)

            // Small natural variation per letter.
            let scale = 1 + CGFloat.random(in: -0.045...0.045, using: &rng)
            let rotation = CGFloat.random(in: -0.035...0.035, using: &rng)
            let lift = CGFloat.random(in: -3...3, using: &rng)
            let shiftX = cursor - box.minX * scale
            let letterStrokes = Self.place(sample, scale: scale, rotation: rotation,
                                           pivot: CGPoint(x: box.midX, y: -50),
                                           offset: CGPoint(x: shiftX, y: lift), using: &rng)
            output.append(contentsOf: letterStrokes)

            // Where the letter ended up, for placing marks.
            let letterRect = letterStrokes.flatMap(\.points).reduce(CGRect.null) {
                $0.union(CGRect(origin: $1.location, size: .zero))
            }

            if resolved.umlautDots {
                let dotY = min(CGFloat(-135), letterRect.minY - 22) + lift
                for fraction in [0.3, 0.72] {
                    let x = letterRect.minX + letterRect.width * CGFloat(fraction)
                    output.append(Self.dot(at: CGPoint(x: x, y: dotY), using: &rng))
                }
            }

            if resolved.dotBelow {
                let y = max(letterRect.maxY, 0) + 24
                output.append(Self.dot(at: CGPoint(x: letterRect.midX, y: y), using: &rng))
            }

            var markFloor = letterRect.minY - 14 // marks must stay above this line
            for tone in resolved.tones {
                let markStrokes = toneMark(tone, centeredAt: letterRect.midX, bottomAtMost: markFloor, using: &rng)
                output.append(contentsOf: markStrokes)
                let markTop = markStrokes.flatMap(\.points).map(\.location.y).min() ?? markFloor
                markFloor = markTop - 10
            }

            cursor += box.width * scale + CGFloat.random(in: 13...21, using: &rng)
        }
        return output
    }

    /// Copies a sample's strokes with a slight size change, tilt and wobble.
    private static func place<G: RandomNumberGenerator>(_ sample: PKDrawing, scale: CGFloat, rotation: CGFloat,
                                                       pivot: CGPoint, offset: CGPoint,
                                                       using rng: inout G) -> [UnitStroke] {
        let cosR = cos(rotation), sinR = sin(rotation)
        return sample.strokes.map { stroke in
            let phase = CGFloat.random(in: 0...(2 * .pi), using: &rng)
            let wobble: CGFloat = 1.0
            let points = stroke.path.enumerated().map { index, point -> PKStrokePoint in
                let source = point.location.applying(stroke.transform)
                let dx = (source.x - pivot.x) * scale
                let dy = (source.y - pivot.y) * scale
                var p = CGPoint(x: pivot.x + dx * cosR - dy * sinR + offset.x,
                                y: pivot.y + dx * sinR + dy * cosR + offset.y)
                p.x += sin(phase + CGFloat(index) * 0.35) * wobble
                p.y += cos(phase * 1.3 + CGFloat(index) * 0.29) * wobble
                return PKStrokePoint(location: p, timeOffset: point.timeOffset, size: point.size,
                                     opacity: point.opacity, force: point.force,
                                     azimuth: point.azimuth, altitude: point.altitude)
            }
            return UnitStroke(points: points)
        }
    }

    /// A tiny stroke that reads as a dot (umlaut dots, the dot under ẹ ọ ṣ).
    private static func dot<G: RandomNumberGenerator>(at center: CGPoint, using rng: inout G) -> UnitStroke {
        let start = CGPoint(x: center.x + .random(in: -2...2, using: &rng), y: center.y + .random(in: -3...3, using: &rng))
        let end = CGPoint(x: start.x + 2.5, y: start.y + 2)
        return UnitStroke(points: line([start, end]))
    }

    private static func line(_ locations: [CGPoint]) -> [PKStrokePoint] {
        locations.enumerated().map { index, location in
            PKStrokePoint(location: location, timeOffset: Double(index) * 0.02, size: CGSize(width: 3, height: 3),
                          opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
    }

    /// A tone mark above a letter: from your own samples, or a simple stroke if you haven't written one yet.
    private func toneMark<G: RandomNumberGenerator>(_ tone: Unicode.Scalar, centeredAt centerX: CGFloat,
                                                    bottomAtMost floor: CGFloat, using rng: inout G) -> [UnitStroke] {
        if let key = GlyphLibrary.toneMarkKeys[tone], let samples = glyphs[key], let sample = samples.randomElement(using: &rng) {
            let box = Self.bounds(of: sample)
            let dy = box.maxY > floor ? floor - box.maxY : 0
            return Self.place(sample, scale: 1 + .random(in: -0.05...0.05, using: &rng),
                              rotation: .random(in: -0.05...0.05, using: &rng),
                              pivot: CGPoint(x: box.midX, y: box.midY),
                              offset: CGPoint(x: centerX - box.midX, y: dy), using: &rng)
        }
        let bottom = min(floor, -112)
        let points: [CGPoint]
        switch tone {
        case "\u{0301}": points = [CGPoint(x: centerX - 9, y: bottom), CGPoint(x: centerX + 9, y: bottom - 26)]
        case "\u{0300}": points = [CGPoint(x: centerX - 9, y: bottom - 26), CGPoint(x: centerX + 9, y: bottom)]
        default: points = [CGPoint(x: centerX - 15, y: bottom - 6), CGPoint(x: centerX + 15, y: bottom - 6)]
        }
        return [UnitStroke(points: Self.line(points))]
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
