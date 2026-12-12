import Foundation
import PencilKit

/// Your own handwriting samples: a few versions of every letter, digit and punctuation mark.
///
/// Every sample is stored "normalized": the baseline is at y = 0, the x-height
/// (height of a small "x") is 100 units, and the ink starts at x = 0.
struct GlyphLibrary: Codable {
    /// Character -> list of samples, each a PencilKit drawing.
    var samples: [String: [Data]] = [:]

    static let xHeight: CGFloat = 100
    static let samplesPerCharacter = 3

    struct Section: Identifiable {
        var id: String { title }
        var title: String
        var characters: [Character]
    }

    static let sections: [Section] = [
        Section(title: "Small letters", characters: Array("abcdefghijklmnopqrstuvwxyz")),
        Section(title: "Capital letters", characters: Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")),
        Section(title: "German letters", characters: Array("äöüÄÖÜß")),
        Section(title: "Numbers", characters: Array("0123456789")),
        Section(title: "Punctuation", characters: Array(".,!?-':;()\"")),
    ]

    static var allCharacters: [Character] { sections.flatMap(\.characters) }

    func drawings(for character: Character) -> [PKDrawing] {
        (samples[String(character)] ?? []).compactMap { try? PKDrawing(data: $0) }
    }

    func hasSamples(for character: Character) -> Bool {
        !(samples[String(character)] ?? []).isEmpty
    }

    var completedCount: Int {
        Self.allCharacters.filter(hasSamples).count
    }

    var isEmpty: Bool { samples.values.allSatisfy(\.isEmpty) }
}

/// Saves and loads the handwriting samples (Documents/Handwriting/glyphs.json).
@MainActor
final class GlyphStore: ObservableObject {
    @Published private(set) var library = GlyphLibrary()

    private let url = Storage.directory("Handwriting").appendingPathComponent("glyphs.json")

    init() {
        library = Storage.read(GlyphLibrary.self, from: url) ?? GlyphLibrary()
    }

    func setSamples(_ drawings: [PKDrawing], for character: Character) {
        library.samples[String(character)] = drawings.map { $0.dataRepresentation() }
        Storage.write(library, to: url)
    }

    func removeSamples(for character: Character) {
        library.samples[String(character)] = nil
        Storage.write(library, to: url)
    }

    func resetAll() {
        library = GlyphLibrary()
        Storage.write(library, to: url)
    }
}
