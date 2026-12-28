import SwiftUI
import PencilKit

/// The paper behind the ink: white, with lines, squares or dots like a real notebook page.
final class PaperView: UIView {
    var style: PaperStyle = .ruled {
        didSet { if style != oldValue { setNeedsDisplay() } }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentMode = .redraw
        isUserInteractionEnabled = false
        backgroundColor = .white
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.18
        layer.shadowRadius = 8
        layer.shadowOffset = CGSize(width: 0, height: 2)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.shadowPath = UIBezierPath(rect: bounds).cgPath
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        UIColor.white.setFill()
        context.fill(bounds)
        let scale = bounds.width / PageSize.width
        let line = UIColor(red: 0.72, green: 0.80, blue: 0.88, alpha: 1)

        switch style {
        case .blank:
            break
        case .ruled:
            line.setFill()
            var y: CGFloat = 120
            while y < PageSize.height - 40 {
                context.fill(CGRect(x: 0, y: y * scale, width: bounds.width, height: max(1, scale)))
                y += 36
            }
            UIColor(red: 0.93, green: 0.55, blue: 0.55, alpha: 0.8).setFill()
            context.fill(CGRect(x: 80 * scale, y: 0, width: max(1, scale), height: bounds.height))
        case .grid:
            line.withAlphaComponent(0.7).setFill()
            var position: CGFloat = 30
            while position < PageSize.width {
                context.fill(CGRect(x: position * scale, y: 0, width: max(0.7, scale * 0.8), height: bounds.height))
                position += 30
            }
            position = 30
            while position < PageSize.height {
                context.fill(CGRect(x: 0, y: position * scale, width: bounds.width, height: max(0.7, scale * 0.8)))
                position += 30
            }
        case .dotted:
            UIColor(red: 0.62, green: 0.68, blue: 0.75, alpha: 1).setFill()
            let radius = max(1, 1.5 * scale)
            var y: CGFloat = 30
            while y < PageSize.height {
                var x: CGFloat = 30
                while x < PageSize.width {
                    context.fillEllipse(in: CGRect(x: x * scale - radius, y: y * scale - radius, width: radius * 2, height: radius * 2))
                    x += 30
                }
                y += 30
            }
        }
    }
}

/// The PencilKit canvas for one page. It tells us when it's on screen, so the tool picker can attach.
final class PageCanvasView: PKCanvasView {
    var onAttachedToWindow: ((PageCanvasView) -> Void)?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { onAttachedToWindow?(self) }
    }
}

/// A fixed-size paper page on a grey desk, fitted to the screen width, like GoodNotes.
/// You scroll up and down within the page; other pages are separate.
final class PageContainerView: UIView {
    let paperView = PaperView()
    let canvas = PageCanvasView(frame: .zero)
    private var fittedWidth: CGFloat = 0
    static let margin: CGFloat = 18

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .systemGray5
        addSubview(paperView)
        addSubview(canvas)
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.overrideUserInterfaceStyle = .light
        canvas.alwaysBounceVertical = true
        canvas.contentInsetAdjustmentBehavior = .never
        let margin = Self.margin
        canvas.contentInset = UIEdgeInsets(top: margin, left: margin, bottom: margin, right: margin)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        canvas.frame = bounds
        let available = bounds.width - 2 * Self.margin
        guard available > 0, available != fittedWidth else {
            updatePaperFrame()
            return
        }
        fittedWidth = available
        let scale = available / PageSize.width
        // The page fits the width; pinch with two fingers to zoom in up to 4×.
        canvas.minimumZoomScale = scale
        canvas.maximumZoomScale = scale * 4
        canvas.zoomScale = scale
        updateContentSize()
        canvas.contentOffset = CGPoint(x: -Self.margin, y: -Self.margin)
        updatePaperFrame()
    }

    /// The scrollable area is always exactly one page at the current zoom.
    func updateContentSize() {
        let scale = canvas.zoomScale
        let size = CGSize(width: PageSize.width * scale, height: PageSize.height * scale)
        if canvas.contentSize != size { canvas.contentSize = size }
    }

    /// Back to the whole page width.
    func resetZoom() {
        canvas.setZoomScale(canvas.minimumZoomScale, animated: true)
    }

    /// Keeps the paper exactly under the page while you scroll and zoom.
    func updatePaperFrame() {
        let scale = canvas.zoomScale
        paperView.frame = CGRect(x: -canvas.contentOffset.x, y: -canvas.contentOffset.y,
                                 width: PageSize.width * scale, height: PageSize.height * scale)
    }

    func scrollToTop() {
        canvas.zoomScale = canvas.minimumZoomScale
        updateContentSize()
        canvas.setContentOffset(CGPoint(x: -Self.margin, y: -Self.margin), animated: false)
        updatePaperFrame()
    }
}

/// SwiftUI wrapper for one page, with Apple's floating tool picker.
/// When "Draw only with Apple Pencil" is on, swipe left or right with a finger to turn the page.
struct PageCanvas: UIViewRepresentable {
    @Binding var drawing: PKDrawing
    /// Changes when you turn to another page, so the canvas jumps back to the top.
    var pageID: UUID
    var pencilOnly: Bool
    var paper: PaperStyle
    var onSwipeToNext: () -> Void
    var onSwipeToPrevious: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> PageContainerView {
        let container = PageContainerView(frame: .zero)
        let canvas = container.canvas
        let coordinator = context.coordinator
        coordinator.container = container
        coordinator.pageID = pageID
        container.paperView.style = paper

        canvas.drawing = drawing
        coordinator.lastDrawingFromCanvas = drawing
        canvas.delegate = coordinator
        canvas.drawingPolicy = pencilOnly ? .pencilOnly : .anyInput
        canvas.tool = PKInkingTool(.pen, color: .black, width: 3)

        // Double-tap with two fingers to go back to the whole page width.
        let resetTap = UITapGestureRecognizer(target: coordinator, action: #selector(Coordinator.resetZoom))
        resetTap.numberOfTouchesRequired = 2
        resetTap.numberOfTapsRequired = 2
        canvas.addGestureRecognizer(resetTap)

        for direction in [UISwipeGestureRecognizer.Direction.left, .right] {
            let swipe = UISwipeGestureRecognizer(target: coordinator, action: #selector(Coordinator.swiped(_:)))
            swipe.direction = direction
            swipe.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
            swipe.delegate = coordinator
            swipe.isEnabled = pencilOnly
            canvas.addGestureRecognizer(swipe)
            coordinator.swipes.append(swipe)
        }

        let picker = coordinator.toolPicker
        picker.addObserver(canvas)
        canvas.onAttachedToWindow = { canvas in
            picker.setVisible(true, forFirstResponder: canvas)
            canvas.becomeFirstResponder()
        }
        return container
    }

    func updateUIView(_ container: PageContainerView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        let canvas = container.canvas
        container.paperView.style = paper
        canvas.drawingPolicy = pencilOnly ? .pencilOnly : .anyInput
        coordinator.swipes.forEach { $0.isEnabled = pencilOnly }

        let turnedPage = coordinator.pageID != pageID
        coordinator.pageID = pageID
        // Only push a drawing in when it came from outside (another page, a rewrite, undo),
        // never an older copy of what's already on screen.
        if turnedPage || (drawing != coordinator.lastDrawingFromCanvas && drawing != canvas.drawing) {
            coordinator.isApplyingExternalChange = true
            canvas.drawing = drawing
            coordinator.lastDrawingFromCanvas = drawing
            coordinator.isApplyingExternalChange = false
            // Undo shouldn't reach back into another page.
            canvas.undoManager?.removeAllActions()
        }
        if turnedPage {
            container.scrollToTop()
        }
    }

    static func dismantleUIView(_ container: PageContainerView, coordinator: Coordinator) {
        coordinator.toolPicker.setVisible(false, forFirstResponder: container.canvas)
        coordinator.toolPicker.removeObserver(container.canvas)
        container.canvas.onAttachedToWindow = nil
    }

    final class Coordinator: NSObject, PKCanvasViewDelegate, UIGestureRecognizerDelegate {
        var parent: PageCanvas
        let toolPicker = PKToolPicker()
        weak var container: PageContainerView?
        var swipes: [UISwipeGestureRecognizer] = []
        var isApplyingExternalChange = false
        var lastDrawingFromCanvas = PKDrawing()
        var pageID: UUID?

        init(_ parent: PageCanvas) {
            self.parent = parent
        }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            guard !isApplyingExternalChange else { return }
            let newDrawing = canvasView.drawing
            lastDrawingFromCanvas = newDrawing
            parent.drawing = newDrawing
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            container?.updatePaperFrame()
        }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            container?.updateContentSize()
            container?.updatePaperFrame()
        }

        @objc func resetZoom() {
            container?.resetZoom()
        }

        @objc func swiped(_ gesture: UISwipeGestureRecognizer) {
            // Turning pages only when the whole page is in view; zoomed in, a swipe just moves around.
            if let canvas = container?.canvas, canvas.zoomScale > canvas.minimumZoomScale + 0.01 { return }
            if gesture.direction == .left {
                parent.onSwipeToNext()
            } else {
                parent.onSwipeToPrevious()
            }
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }
    }
}
