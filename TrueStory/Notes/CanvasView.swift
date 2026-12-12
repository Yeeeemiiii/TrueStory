import SwiftUI
import PencilKit

/// A PencilKit canvas that grows downward as you write, like an endless page.
final class NotebookCanvasView: PKCanvasView {
    override func layoutSubviews() {
        super.layoutSubviews()
        updateContentSize()
    }

    func updateContentSize() {
        let neededHeight = max(bounds.height * 1.5, drawing.bounds.maxY + 600)
        let size = CGSize(width: bounds.width, height: neededHeight)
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
        let canvas = NotebookCanvasView()
        canvas.drawing = drawing
        canvas.delegate = context.coordinator
        canvas.drawingPolicy = pencilOnly ? .pencilOnly : .anyInput
        canvas.tool = PKInkingTool(.pen, color: .black, width: 3)
        // A white "paper" look, so ink colours stay the same in dark mode.
        canvas.backgroundColor = .white
        canvas.overrideUserInterfaceStyle = .light
        canvas.isOpaque = true
        canvas.alwaysBounceVertical = true

        if showsToolPicker {
            let picker = context.coordinator.toolPicker
            picker.addObserver(canvas)
            picker.setVisible(true, forFirstResponder: canvas)
            DispatchQueue.main.async {
                canvas.becomeFirstResponder()
            }
        }
        return canvas
    }

    func updateUIView(_ canvas: NotebookCanvasView, context: Context) {
        context.coordinator.parent = self
        canvas.drawingPolicy = pencilOnly ? .pencilOnly : .anyInput
        if canvas.drawing != drawing {
            context.coordinator.isApplyingExternalChange = true
            canvas.drawing = drawing
            context.coordinator.isApplyingExternalChange = false
            canvas.updateContentSize()
        }
    }

    static func dismantleUIView(_ canvas: NotebookCanvasView, coordinator: Coordinator) {
        coordinator.toolPicker.setVisible(false, forFirstResponder: canvas)
        coordinator.toolPicker.removeObserver(canvas)
    }

    final class Coordinator: NSObject, PKCanvasViewDelegate {
        var parent: CanvasView
        let toolPicker = PKToolPicker()
        var isApplyingExternalChange = false

        init(_ parent: CanvasView) {
            self.parent = parent
        }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            (canvasView as? NotebookCanvasView)?.updateContentSize()
            guard !isApplyingExternalChange else { return }
            let newDrawing = canvasView.drawing
            DispatchQueue.main.async {
                if self.parent.drawing != newDrawing {
                    self.parent.drawing = newDrawing
                }
            }
        }
    }
}
