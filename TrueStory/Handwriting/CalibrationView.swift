import SwiftUI
import PencilKit

/// "Teach TrueStory your handwriting": an overview of every character, showing which are done.
struct CalibrationView: View {
    @EnvironmentObject private var glyphs: GlyphStore
    @State private var writing: CharacterSelection?
    @State private var confirmReset = false

    struct CharacterSelection: Identifiable {
        let character: Character
        var id: String { String(character) }
    }

    var body: some View {
        List {
            Section {
                Text("Write each letter three times, the way you normally write. TrueStory uses these to rewrite corrected words in your own handwriting. Start with the small letters; you can come back for the rest any time.")
                    .font(.app(.callout))
                    .foregroundStyle(.secondary)
                ProgressView(value: Double(glyphs.library.completedCount), total: Double(GlyphLibrary.allCharacters.count)) {
                    Text("\(glyphs.library.completedCount) of \(GlyphLibrary.allCharacters.count) done")
                }
                Button("Start with the next missing letter") {
                    if let next = GlyphLibrary.allCharacters.first(where: { !glyphs.library.hasSamples(for: $0) }) {
                        writing = CharacterSelection(character: next)
                    }
                }
                .disabled(glyphs.library.completedCount == GlyphLibrary.allCharacters.count)
            }

            ForEach(GlyphLibrary.sections) { section in
                Section(section.title) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 44)), count: 10), spacing: 10) {
                        ForEach(section.characters, id: \.self) { character in
                            Button {
                                writing = CharacterSelection(character: character)
                            } label: {
                                let done = glyphs.library.hasSamples(for: character)
                                Text(String(character))
                                    .font(.app(.title2, weight: .medium))
                                    .frame(maxWidth: .infinity, minHeight: 48)
                                    .background(done ? Color.green.opacity(0.18) : Color.secondary.opacity(0.1),
                                                in: RoundedRectangle(cornerRadius: 10))
                                    .overlay(alignment: .topTrailing) {
                                        if done {
                                            Image(systemName: "checkmark.circle.fill")
                                                .font(.app(.caption))
                                                .foregroundStyle(.green)
                                                .padding(3)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }

            Section {
                Button("Delete all handwriting samples", role: .destructive) { confirmReset = true }
            }
        }
        .navigationTitle("Your handwriting")
        .fullScreenCover(item: $writing) { selection in
            CalibrationWriterView(startCharacter: selection.character)
                .environmentObject(glyphs)
        }
        .confirmationDialog("Delete all samples?", isPresented: $confirmReset) {
            Button("Delete all", role: .destructive) { glyphs.resetAll() }
        }
    }
}

/// Layout of the writing boxes, in canvas points.
enum CalibrationGuide {
    static let boxWidth: CGFloat = 220
    static let boxHeight: CGFloat = 260
    static let capLine: CGFloat = 50
    static let xLine: CGFloat = 110
    static let baseline: CGFloat = 170
    static let descender: CGFloat = 230
    static var xHeight: CGFloat { baseline - xLine }
    static let boxes = GlyphLibrary.samplesPerCharacter
    static var canvasSize: CGSize { CGSize(width: boxWidth * CGFloat(boxes), height: boxHeight) }
}

/// Write one character three times, then move on to the next.
struct CalibrationWriterView: View {
    @EnvironmentObject private var glyphs: GlyphStore
    @Environment(\.dismiss) private var dismiss
    @State private var index: Int
    @State private var drawing = PKDrawing()
    @State private var message: String?

    private let characters = GlyphLibrary.allCharacters

    init(startCharacter: Character) {
        _index = State(initialValue: GlyphLibrary.allCharacters.firstIndex(of: startCharacter) ?? 0)
    }

    private var character: Character { characters[index] }

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Text("Write  \(String(character))  once in each box")
                    .font(.app(.largeTitle, weight: .bold))
                Text(hint)
                    .foregroundStyle(.secondary)

                ZStack {
                    GuideLines()
                    CalibrationCanvas(drawing: $drawing)
                }
                .frame(width: CalibrationGuide.canvasSize.width, height: CalibrationGuide.canvasSize.height)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.secondary.opacity(0.4)))

                if let message {
                    Text(message).foregroundStyle(.orange)
                }
                if glyphs.library.hasSamples(for: character) {
                    Label("Already saved. Writing it again replaces it.", systemImage: "checkmark.circle")
                        .foregroundStyle(.green)
                }

                HStack(spacing: 16) {
                    Button { move(by: -1) } label: { Label("Back", systemImage: "chevron.left") }
                        .disabled(index == 0)
                    Button("Clear") { drawing = PKDrawing(); message = nil }
                    Button("Skip") { move(by: 1) }
                        .disabled(index == characters.count - 1)
                    Button { saveAndNext() } label: { Label("Save & next", systemImage: "chevron.right") }
                        .buttonStyle(.borderedProminent)
                        .disabled(drawing.strokes.isEmpty)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                Spacer()
            }
            .padding(.top, 32)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .principal) {
                    Text("\(index + 1) of \(characters.count)").foregroundStyle(.secondary)
                }
            }
        }
        .appStyle()
    }

    private var hint: String {
        if GlyphLibrary.isToneMarkKey(character) {
            return "Write only the mark, where it sits above a small letter: just above the upper blue line."
        }
        if character.isLowercase {
            return "Keep the body of the letter between the two blue lines. Tails go below the baseline."
        }
        if character.isUppercase || character.isNumber {
            return "Sit it on the baseline; the top reaches the upper grey line."
        }
        return "Place it where it would normally sit next to letters."
    }

    private func move(by step: Int) {
        index = min(max(index + step, 0), characters.count - 1)
        drawing = PKDrawing()
        message = nil
    }

    private func saveAndNext() {
        let samples = Self.normalizedSamples(from: drawing)
        guard !samples.isEmpty else {
            message = "Nothing found inside the boxes. Try again."
            return
        }
        glyphs.setSamples(samples, for: character)
        if index == characters.count - 1 {
            dismiss()
        } else {
            move(by: 1)
        }
    }

    /// Splits the ink into one sample per box and converts it to normalized units.
    static func normalizedSamples(from drawing: PKDrawing) -> [PKDrawing] {
        let unit = GlyphLibrary.xHeight / CalibrationGuide.xHeight
        var samples: [PKDrawing] = []
        for box in 0..<CalibrationGuide.boxes {
            let minBoxX = CGFloat(box) * CalibrationGuide.boxWidth
            let range = minBoxX..<(minBoxX + CalibrationGuide.boxWidth)
            let strokes = drawing.strokes.filter { range.contains($0.renderBounds.midX) }
            guard !strokes.isEmpty else { continue }
            let xs = strokes.flatMap { stroke in stroke.path.map { $0.location.applying(stroke.transform).x } }
            let left = xs.min() ?? minBoxX
            let normalized = strokes.map { stroke -> PKStroke in
                let points = stroke.path.map { point -> PKStrokePoint in
                    let p = point.location.applying(stroke.transform)
                    return PKStrokePoint(location: CGPoint(x: (p.x - left) * unit, y: (p.y - CalibrationGuide.baseline) * unit),
                                         timeOffset: point.timeOffset, size: point.size, opacity: point.opacity,
                                         force: point.force, azimuth: point.azimuth, altitude: point.altitude)
                }
                return PKStroke(ink: stroke.ink, path: PKStrokePath(controlPoints: points, creationDate: stroke.path.creationDate),
                                transform: .identity, mask: nil)
            }
            samples.append(PKDrawing(strokes: normalized))
        }
        return samples
    }
}

/// The ruled guide lines behind the writing boxes.
private struct GuideLines: View {
    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white))
            for box in 0..<CalibrationGuide.boxes {
                let x0 = CGFloat(box) * CalibrationGuide.boxWidth
                let guides: [(CGFloat, Color, [CGFloat])] = [
                    (CalibrationGuide.capLine, .gray.opacity(0.5), [4, 4]),
                    (CalibrationGuide.xLine, .blue.opacity(0.5), [6, 4]),
                    (CalibrationGuide.baseline, .blue.opacity(0.8), []),
                    (CalibrationGuide.descender, .gray.opacity(0.5), [4, 4]),
                ]
                for (y, color, dash) in guides {
                    var path = Path()
                    path.move(to: CGPoint(x: x0 + 12, y: y))
                    path.addLine(to: CGPoint(x: x0 + CalibrationGuide.boxWidth - 12, y: y))
                    context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 1, dash: dash))
                }
                if box > 0 {
                    var divider = Path()
                    divider.move(to: CGPoint(x: x0, y: 0))
                    divider.addLine(to: CGPoint(x: x0, y: size.height))
                    context.stroke(divider, with: .color(.gray.opacity(0.35)), lineWidth: 1)
                }
            }
        }
    }
}

/// A plain transparent canvas with a fixed black pen, no tool picker.
private struct CalibrationCanvas: UIViewRepresentable {
    @Binding var drawing: PKDrawing

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> PKCanvasView {
        let canvas = PKCanvasView()
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.overrideUserInterfaceStyle = .light
        canvas.drawingPolicy = .anyInput
        canvas.tool = PKInkingTool(.pen, color: .black, width: 4)
        canvas.isScrollEnabled = false
        canvas.drawing = drawing
        canvas.delegate = context.coordinator
        return canvas
    }

    func updateUIView(_ canvas: PKCanvasView, context: Context) {
        context.coordinator.parent = self
        if canvas.drawing != drawing {
            canvas.drawing = drawing
        }
    }

    final class Coordinator: NSObject, PKCanvasViewDelegate {
        var parent: CalibrationCanvas
        init(_ parent: CalibrationCanvas) { self.parent = parent }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            let newDrawing = canvasView.drawing
            DispatchQueue.main.async {
                if self.parent.drawing != newDrawing { self.parent.drawing = newDrawing }
            }
        }
    }
}
