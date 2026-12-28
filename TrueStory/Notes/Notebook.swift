import SwiftUI

/// The size of one page, in page points (A4 proportions). Pages are fixed, like paper.
enum PageSize {
    static let width: CGFloat = 820
    static let height: CGFloat = 1160
    static var size: CGSize { CGSize(width: width, height: height) }
    static var rect: CGRect { CGRect(origin: .zero, size: size) }
}

/// The paper printed on every page of a notebook.
enum PaperStyle: String, Codable, CaseIterable, Identifiable {
    case blank, ruled, grid, dotted

    var id: String { rawValue }

    var label: String {
        switch self {
        case .blank: return "Blank"
        case .ruled: return "Lined"
        case .grid: return "Squared"
        case .dotted: return "Dotted"
        }
    }
}

/// Colours for notebooks and sections, chosen to read well in light and dark mode.
enum NotebookColor: String, Codable, CaseIterable, Identifiable {
    case teal, blue, purple, pink, red, orange, yellow, green, gray

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .teal: return Color(red: 0.10, green: 0.62, blue: 0.60)
        case .blue: return Color(red: 0.25, green: 0.55, blue: 0.95)
        case .purple: return Color(red: 0.58, green: 0.42, blue: 0.90)
        case .pink: return Color(red: 0.93, green: 0.40, blue: 0.62)
        case .red: return Color(red: 0.90, green: 0.33, blue: 0.30)
        case .orange: return Color(red: 0.96, green: 0.58, blue: 0.20)
        case .yellow: return Color(red: 0.92, green: 0.76, blue: 0.18)
        case .green: return Color(red: 0.30, green: 0.70, blue: 0.38)
        case .gray: return Color(red: 0.55, green: 0.58, blue: 0.62)
        }
    }

    /// The next colour after this one, so new sections get different colours.
    var next: NotebookColor {
        let all = Self.allCases
        return all[(all.firstIndex(of: self)! + 1) % all.count]
    }
}

/// A section inside a notebook, like a tab in OneNote: one class or lecture.
struct NotebookSection: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var color: NotebookColor
    var createdAt = Date()
    /// The page you were on last time, so the section opens there again.
    var lastPageID: UUID?
}

/// A notebook for one subject. It holds sections (classes, lectures), and they hold the pages.
struct Notebook: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var color: NotebookColor
    var paper: PaperStyle
    var createdAt = Date()
    var sections: [NotebookSection] = []
}
