import SwiftUI
import UIKit

/// The app's typeface (Nunito Sans) and look. All sizes follow Dynamic Type,
/// so text still grows and shrinks with the iPad's text size setting.
enum AppFont {
    static func postScriptName(for weight: Font.Weight) -> String {
        if weight == .ultraLight || weight == .thin || weight == .light { return "NunitoSans-Light" }
        if weight == .medium { return "NunitoSans-Medium" }
        if weight == .semibold { return "NunitoSans-SemiBold" }
        if weight == .bold { return "NunitoSans-Bold" }
        if weight == .heavy || weight == .black { return "NunitoSans-ExtraBold" }
        return "NunitoSans-Regular"
    }

    /// Apple's default point sizes for each text style (at the standard text size).
    static func size(for style: Font.TextStyle) -> CGFloat {
        switch style {
        case .largeTitle: return 34
        case .title: return 28
        case .title2: return 22
        case .title3: return 20
        case .headline: return 17
        case .body: return 17
        case .callout: return 16
        case .subheadline: return 15
        case .footnote: return 13
        case .caption: return 12
        case .caption2: return 11
        @unknown default: return 17
        }
    }

    static func defaultWeight(for style: Font.TextStyle) -> Font.Weight {
        style == .headline ? .semibold : .regular
    }

    /// A UIKit font in Nunito Sans that scales with Dynamic Type.
    static func uiFont(_ style: UIFont.TextStyle, size: CGFloat, weight: Font.Weight) -> UIFont {
        guard let font = UIFont(name: postScriptName(for: weight), size: size) else {
            return UIFont.preferredFont(forTextStyle: style)
        }
        return UIFontMetrics(forTextStyle: style).scaledFont(for: font)
    }

    /// Navigation bar titles, bar buttons and segmented pickers are UIKit, so style them here.
    @MainActor
    static func configureUIKit() {
        let title = uiFont(.headline, size: 17, weight: .bold)
        let largeTitle = uiFont(.largeTitle, size: 34, weight: .bold)
        let button = uiFont(.body, size: 17, weight: .regular)
        let doneButton = uiFont(.body, size: 17, weight: .bold)

        func style(_ appearance: UINavigationBarAppearance) {
            appearance.titleTextAttributes[.font] = title
            appearance.largeTitleTextAttributes[.font] = largeTitle
            appearance.buttonAppearance.normal.titleTextAttributes[.font] = button
            appearance.doneButtonAppearance.normal.titleTextAttributes[.font] = doneButton
        }

        let standard = UINavigationBarAppearance()
        standard.configureWithDefaultBackground()
        style(standard)
        let edge = UINavigationBarAppearance()
        edge.configureWithTransparentBackground()
        style(edge)

        let bar = UINavigationBar.appearance()
        bar.standardAppearance = standard
        bar.compactAppearance = standard
        bar.scrollEdgeAppearance = edge
        bar.compactScrollEdgeAppearance = edge

        let segmented = UISegmentedControl.appearance()
        segmented.setTitleTextAttributes([.font: uiFont(.subheadline, size: 14, weight: .semibold)], for: .normal)
    }
}

extension Font {
    /// Nunito Sans in a Dynamic Type text style, e.g. `.app(.title3)` or `.app(.callout, weight: .medium)`.
    static func app(_ style: Font.TextStyle = .body, weight: Font.Weight? = nil) -> Font {
        .custom(AppFont.postScriptName(for: weight ?? AppFont.defaultWeight(for: style)),
                size: AppFont.size(for: style), relativeTo: style)
    }

    /// Nunito Sans at a custom size that still scales with Dynamic Type.
    static func app(size: CGFloat, weight: Font.Weight = .regular, relativeTo style: Font.TextStyle = .body) -> Font {
        .custom(AppFont.postScriptName(for: weight), size: size, relativeTo: style)
    }
}

extension View {
    /// Nunito Sans as the default font. Applied to the main screen and to every sheet.
    func appStyle() -> some View {
        font(.app())
    }
}
