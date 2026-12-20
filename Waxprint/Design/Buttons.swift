import SwiftUI

/// The dock's actions: `primary` is the one accent action per screen,
/// `quiet` a secondary one, `done` the Added state. All are capsules.
struct CTAButtonStyle: ButtonStyle {
    enum Kind { case primary, quiet, done }
    var kind: Kind = .primary
    /// Two lines: the action and what it acts on ("Add this one / Delta Pressing").
    var tall = false

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.dynamicTypeSize) private var typeSize

    func makeBody(configuration: Configuration) -> some View {
        // At accessibility sizes the label wraps rather than truncates, and
        // the capsule becomes a rounded rectangle to hold the lines.
        let large = typeSize.isAccessibilitySize
        let shape = RoundedRectangle(cornerRadius: large ? Radius.xl : 999, style: .continuous)
        let fill: Color = switch kind {
        case .primary: configuration.isPressed ? .accentPressed : .accent
        case .quiet: Color.textPrimary.opacity(configuration.isPressed ? 0.16 : 0.09)
        case .done: .successSoft
        }
        let ink: Color = switch kind {
        case .primary: .onAccent
        case .quiet: .textPrimary
        case .done: .success
        }
        configuration.label
            .font(.title3.weight(.semibold))
            .labelStyle(CTALabelStyle())
            .lineLimit(large ? nil : tall ? 2 : 1)
            .minimumScaleFactor(large ? 1 : 0.75)
            .fixedSize(horizontal: false, vertical: large)
            .multilineTextAlignment(.center)
            .foregroundStyle(ink)
            .padding(.horizontal, Space.s5)
            .padding(.vertical, Space.s2)
            .frame(maxWidth: .infinity, minHeight: tall ? 60 : Size.dockButton)
            .background(fill, in: shape)
            .contentShape(shape)
            .opacity(isEnabled ? 1 : Opacity.disabled)
    }
}

private struct CTALabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 10) {
            configuration.icon
            configuration.title
        }
    }
}

extension ButtonStyle where Self == CTAButtonStyle {
    static var cta: CTAButtonStyle { CTAButtonStyle() }
    static var ctaQuiet: CTAButtonStyle { CTAButtonStyle(kind: .quiet) }
}

/// A round 52 pt dock button: Previous question, voice on and off.
struct DockIconButtonStyle: ButtonStyle {
    var tint: Color = .textPrimary
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.title3.weight(.semibold))
            .labelStyle(.iconOnly)
            .foregroundStyle(tint)
            .frame(width: Size.dockButton, height: Size.dockButton)
            .background(Color.textPrimary.opacity(configuration.isPressed ? 0.16 : 0.09), in: .circle)
            .contentShape(.circle)
            .opacity(isEnabled ? 1 : Opacity.disabled)
    }
}

/// The mic inside a field: accent-soft at rest, accent with a halo while
/// listening, where it becomes a "Stop" pill with level bars when `stopLabel`.
struct MicButton: View {
    let listening: Bool
    var label = "Say it"
    var stopLabel = false
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.s2) {
                if listening {
                    LevelBars().frame(width: 26, height: 18)
                    if stopLabel { Text("Stop") }
                } else {
                    Image(systemName: "mic.fill")
                }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(listening ? Color.onAccent : .accentText)
            .padding(.horizontal, listening && stopLabel ? 14 : 0)
            .frame(minWidth: Size.tapMin, minHeight: Size.tapMin)
            .background(listening ? Color.accent : .accentSoft, in: .capsule)
            .background(listening ? Color.accent.opacity(0.25) : .clear, in: .capsule.inset(by: -6))
            .opacity(isEnabled ? 1 : Opacity.disabled)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(listening ? "Stop listening" : label)
    }
}

/// The small "Say it" pill on a grade card.
struct SayItButton: View {
    let listening: Bool
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(listening ? "Listening" : "Say it", systemImage: listening ? "waveform" : "mic.fill")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(listening ? Color.onAccent : .accentText)
                .padding(.horizontal, 14)
                .frame(minHeight: Size.tapMin)
                .background(listening ? Color.accent : .accentSoft, in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(listening ? "Listening for the \(label)" : "Say the \(label)")
    }
}

/// Five bars standing in for the microphone's level. They move while
/// listening and hold a still waveform with Reduce Motion.
struct LevelBars: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 15, paused: reduceMotion)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 3) {
                ForEach(0..<5) { i in
                    let still: [CGFloat] = [0.35, 0.7, 1, 0.6, 0.3]
                    let level = reduceMotion ? still[i] : 0.3 + 0.7 * abs(sin(t * (3 + Double(i) * 0.9) + Double(i)))
                    Capsule().frame(width: 2.5).frame(maxHeight: .infinity).scaleEffect(y: level)
                }
            }
        }
        .accessibilityHidden(true)
    }
}
