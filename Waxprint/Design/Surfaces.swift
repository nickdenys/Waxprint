import SwiftUI

extension View {
    /// A card or tile: a fill with a hairline edge (a strong edge with
    /// Increase Contrast), continuous corners, and the raised shadow in light.
    func surface(_ fill: Color = .bgSurface, radius: CGFloat = Radius.lg, edge: Color? = nil) -> some View {
        modifier(SurfaceModifier(fill: fill, radius: radius, edge: edge))
    }
}

private struct SurfaceModifier: ViewModifier {
    let fill: Color
    let radius: CGFloat
    let edge: Color?
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background(fill, in: shape)
            .overlay(shape.strokeBorder(edge ?? (contrast == .increased ? .lineStrong : .lineHairline), lineWidth: edge == nil ? 1 : 1.5))
            .raisedShadow()
    }
}

/// A warning or error banner: its symbol in the status color, text in text-primary.
struct Banner: View {
    enum Kind { case warning, error }
    let kind: Kind
    let text: Text

    init(_ kind: Kind, _ text: Text) {
        self.kind = kind
        self.text = text
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: kind == .warning ? "exclamationmark.triangle.fill" : "xmark.octagon.fill")
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(kind == .warning ? Color.warning : .error)
            text.font(.subheadline).foregroundStyle(.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, Space.s3)
        .background(kind == .warning ? Color.warningSoft : .errorSoft, in: .rect(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// A field message under an input: an error in error, with its symbol.
struct FieldError: View {
    let message: String

    var body: some View {
        Label(message, systemImage: "xmark.octagon")
            .font(.subheadline)
            .foregroundStyle(.error)
            .labelStyle(TopAlignedLabel(spacing: 6))
            .padding(.horizontal, Space.s1)
            .accessibilityAddTraits(.isStaticText)
    }
}

struct TopAlignedLabel: LabelStyle {
    var spacing: CGFloat = 8

    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: spacing) {
            configuration.icon
            configuration.title.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The inset ground of a text field: 56 pt, an accent edge while focused or
/// listening, an error edge when its value doesn't fit.
struct FieldBox<Content: View>: View {
    var highlighted = false
    var failed = false
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 10) { content }
            .padding(.leading, Space.s4)
            .padding(.trailing, 6)
            .frame(minHeight: Size.field)
            .background(Color.bgInset, in: .rect(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(failed ? Color.error : highlighted ? .accent : .clear, lineWidth: 1.5)
            )
    }
}

/// A runout or catalog number, spelled out for VoiceOver: "P B, 4 1 4 4 7".
func spelledOut(_ code: String) -> String {
    code.split(separator: " ").map { $0.map(String.init).joined(separator: " ") }.joined(separator: ", ")
}
