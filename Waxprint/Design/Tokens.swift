import SwiftUI
import UIKit

// The Groove design system's tokens (design-system/tokens.json). Colors are
// asset color sets (Assets.xcassets/Colors), so `Color.bgBase` and
// `.foregroundStyle(.textSecondary)` work directly.

/// The 4 pt grid.
enum Space {
    static let s1: CGFloat = 4
    static let s2: CGFloat = 8
    static let s3: CGFloat = 12
    static let s4: CGFloat = 16
    static let s5: CGFloat = 20
    static let s6: CGFloat = 24
    static let s8: CGFloat = 32
    static let s10: CGFloat = 40
    static let s12: CGFloat = 48
}

enum Radius {
    static let xs: CGFloat = 4
    static let sm: CGFloat = 10
    static let md: CGFloat = 16
    static let lg: CGFloat = 26
    static let xl: CGFloat = 34
}

/// Minimum sizes at the default content size; heights grow with Dynamic Type.
enum Size {
    static let tapMin: CGFloat = 44
    static let answerCompact: CGFloat = 56
    static let tile: CGFloat = 112
    static let tileCode: CGFloat = 80
    static let field: CGFloat = 56
    static let dock: CGFloat = 68
    static let dockButton: CGFloat = 52
    static let swatch: CGFloat = 44
    static let coverRow: CGFloat = 56
    static let coverCompare: CGFloat = 96
    static let coverHero: CGFloat = 240
    static let disc: CGFloat = 128
    static let discQuestion: CGFloat = 220
    static let recordButton: CGFloat = 236
}

enum Opacity {
    static let disabled = 0.4
    /// Options an answer just removed, for the moment before they leave.
    static let drop = 0.35
}

extension Font {
    static let questionHint = Font.title3
    static let answer = Font.title2.weight(.semibold)
    static let count = Font.title3.weight(.semibold).monospacedDigit()
    static let titleLarge = Font.largeTitle.bold()
    static let titleScreen = Font.title.bold()
    static let titleSection = Font.title3.weight(.semibold)
    static let countStep = Font.title.bold().monospacedDigit()
    static let factValue = Font.title2.weight(.semibold)
    static let codeLarge = Font.title2.monospaced().weight(.medium)
    static let code = Font.body.monospaced().weight(.medium)
    static let codeSmall = Font.subheadline.monospaced().weight(.medium)
    static let kicker = Font.caption.monospaced().weight(.medium)
    static let factLabel = Font.caption.weight(.medium)
}

/// Styles larger than Apple's text styles. They take their size from
/// `@ScaledMetric`, so they still follow Dynamic Type.
enum DisplayStyle {
    case questionDisplay, countHero, countHeroSmall, captionLive, tileLabel, grade, tileCode

    fileprivate var spec: (size: CGFloat, weight: Font.Weight, design: Font.Design, relativeTo: Font.TextStyle, tracking: CGFloat) {
        switch self {
        case .questionDisplay: (36, .bold, .default, .largeTitle, -0.02)
        case .countHero: (120, .bold, .default, .largeTitle, -0.06)
        case .countHeroSmall: (64, .bold, .default, .largeTitle, -0.04)
        case .captionLive: (28, .semibold, .default, .title, -0.01)
        case .tileLabel: (24, .semibold, .default, .title2, -0.01)
        case .grade: (40, .bold, .monospaced, .largeTitle, -0.02)
        case .tileCode: (26, .bold, .monospaced, .title2, 0.02)
        }
    }
}

private struct DisplayFont: ViewModifier {
    let style: DisplayStyle
    @ScaledMetric private var size: CGFloat

    init(_ style: DisplayStyle) {
        self.style = style
        _size = ScaledMetric(wrappedValue: style.spec.size, relativeTo: style.spec.relativeTo)
    }

    func body(content: Content) -> some View {
        let spec = style.spec
        // The count is already the biggest thing on screen: it stops at AX1.
        let capped = style == .countHero || style == .countHeroSmall
            ? min(size, UIFontMetrics(forTextStyle: .largeTitle).scaledValue(for: spec.size, compatibleWith: UITraitCollection(preferredContentSizeCategory: .accessibilityMedium)))
            : size
        return content
            .font(.system(size: capped, weight: spec.weight, design: spec.design).monospacedDigit())
            .tracking(spec.tracking * capped)
    }
}

extension View {
    func displayFont(_ style: DisplayStyle) -> some View { modifier(DisplayFont(style)) }

    /// Small capitals above a hero or a group.
    func kicker() -> some View {
        font(.kicker).textCase(.uppercase).tracking(1)
    }

    /// Answer buttons, secondary buttons and grade chips in light mode, so
    /// white keys stand off the warm paper. Dark shows elevation through fills.
    func raisedShadow() -> some View { modifier(Shadow(kind: .raised)) }

    /// Floating things only: the dock, sheets, the scanner's panel, the disc.
    func floatShadow() -> some View { modifier(Shadow(kind: .float)) }
}

private struct Shadow: ViewModifier {
    enum Kind { case raised, float }
    let kind: Kind
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let ink = Color(red: 20 / 255, green: 19 / 255, blue: 23 / 255)
        switch (kind, scheme) {
        case (.raised, .dark): content
        case (.raised, _):
            content.shadow(color: ink.opacity(0.08), radius: 1, y: 1).shadow(color: ink.opacity(0.06), radius: 4, y: 2)
        case (.float, .dark): content.shadow(color: .black.opacity(0.5), radius: 12, y: 8)
        case (.float, _): content.shadow(color: ink.opacity(0.14), radius: 12, y: 8)
        }
    }
}
