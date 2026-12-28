import UIKit
import PencilKit

enum InkRenderer {
    /// Renders ink on white paper, always in light mode so black stays black.
    @MainActor
    static func image(of drawing: PKDrawing, in area: CGRect? = nil, scale: CGFloat = 2) -> UIImage {
        let rect = (area ?? drawing.bounds.insetBy(dx: -20, dy: -20)).integral
        guard rect.width > 0, rect.height > 0 else { return UIImage() }
        var ink = UIImage()
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            ink = drawing.image(from: rect, scale: scale)
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        return UIGraphicsImageRenderer(size: rect.size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: rect.size))
            ink.draw(at: .zero)
        }
    }
}
