import SwiftUI
import PencilKit

/// A PencilKit canvas that grows downward as you write, like an endless page.
final class NotebookCanvasView: PKCanvasView {
    /// Called once the canvas is on screen, so the tool picker can attach to it.
    var onAttachedToWindow: ((NotebookCanvasView) -> Void)?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            onAttachedToWindow?(self)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        updateContentSize()
    }

    func updateContentSize() {
        guard bounds.width > 0, bounds.height > 0 else { return }
        // An empty drawing has "null" bounds whose maxY is infinite, so only use real ink.
        let inkBottom: CGFloat = {
            guard !drawing.strokes.isEmpty else { return 0 }
            let inkBounds = drawing.bounds
            return (inkBounds.isNull || inkBounds.isInfinite) ? 0 : inkBounds.maxY
        }()
        let neededHeight = max(bounds.height * 1.5, inkBottom + 600)
        let size = CGSize(width: bounds.width, height: neededHeight.rounded(.up))
        if contentSize != size {
            contentSize = size
        }
    }
}

/// SwiftUI wrapper around the PencilKit canvas, with Apple's floating tool picker.
struct CanvasView: UIViewRepresentable {
    @Binding var drawing: PKDrawing
    var pencilOnly: Bool
    var showsToolPicker = true

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> NotebookCanvasView {
        let canvas = NotebookCanvasView(frame: .zero)
        canvas.drawing = drawing
        context.coordinator.lastDrawingFromCanvas = drawing
        canvas.delegate = context.coordinator
        canvas.drawingPolicy = pencilOnly ? .pencilOnly : .anyInput
        canvas.tool = PKInkingTool(.pen, color: .black, width: 3)
        // A white "paper" look, so ink colours stay the same in dark mode.
        canvas.backgroundColor = .white
        canvas.overrideUserInterfaceStyle = .light
        canvas.alwaysBounceVertical = true
        canvas.contentInsetAdjustmentBehavior = .never

        if showsToolPicker {
            let picker = context.coordinator.toolPicker
            picker.addObserver(canvas)
            canvas.onAttachedToWindow = { canvas in
                picker.setVisible(true, forFirstResponder: canvas)
                canvas.becomeFirstResponder()
            }
        }
        return canvas
    }

    func updateUIView(_ canvas: NotebookCanvasView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        canvas.drawingPolicy = pencilOnly ? .pencilOnly : .anyInput
        // Only push a drawing into the canvas when it came from outside (loading a note,
        // approving a rewrite, undo), never an older copy of what's already on screen.
        if drawing != coordinator.lastDrawingFromCanvas && drawing != canvas.drawing {
            coordinator.isApplyingExternalChange = true
            canvas.drawing = drawing
            coordinator.lastDrawingFromCanvas = drawing
            coordinator.isApplyingExternalChange = false
            canvas.updateContentSize()
        }
    }

    static func dismantleUIView(_ canvas: NotebookCanvasView, coordinator: Coordinator) {
        coordinator.toolPicker.setVisible(false, forFirstResponder: canvas)
        coordinator.toolPicker.removeObserver(canvas)
        canvas.onAttachedToWindow = nil
    }

    final class Coordinator: NSObject, PKCanvasViewDelegate {
        var parent: CanvasView
        let toolPicker = PKToolPicker()
        var isApplyingExternalChange = false
        var lastDrawingFromCanvas = PKDrawing()

        init(_ parent: CanvasView) {
            self.parent = parent
        }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            (canvasView as? NotebookCanvasView)?.updateContentSize()
            guard !isApplyingExternalChange else { return }
            let newDrawing = canvasView.drawing
            lastDrawingFromCanvas = newDrawing
            parent.drawing = newDrawing
        }
    }
}
