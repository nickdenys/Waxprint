import SwiftUI

/// What voice is doing, as the screen-edge glow shows it from across the
/// room. It repeats what the dock already says in words.
enum GlowState: Equatable {
    case speaking, listening, heard, miss
}

/// The glow at the edge of the screen. Decorative: the dock says the same.
struct EdgeGlow: View {
    let state: GlowState

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        TimelineView(.animation(paused: reduceMotion || state == .heard || state == .miss)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            ZStack {
                if state == .speaking {
                    // A wash from the bottom that breathes between 55 % and 100 %.
                    let breath = reduceMotion ? 1 : 0.775 + 0.225 * sin(t / 1.4 * .pi)
                    VStack {
                        Spacer()
                        EllipticalGradient(colors: [Color.accent.opacity(0.32), .clear], center: .bottom, endRadiusFraction: 0.72)
                            .frame(height: 280)
                    }
                    .opacity(breath)
                } else {
                    ringView(angle: reduceMotion ? 0 : t.truncatingRemainder(dividingBy: 3.2) / 3.2 * 360)
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .transition(.opacity)
    }

    /// The iPhone's display corners, so the ring follows the screen's edge.
    private static let screen = RoundedRectangle(cornerRadius: 55, style: .continuous)

    private func ringView(angle: Double) -> some View {
        let gradient = ring(angle: angle)
        return ZStack {
            Self.screen.strokeBorder(gradient, lineWidth: contrast == .increased ? 4 : 3)
            Self.screen.strokeBorder(gradient, lineWidth: 16)
                .blur(radius: 18)
                .opacity(state == .miss ? 0.5 : 0.85)
        }
    }

    private func ring(angle: Double) -> AngularGradient {
        let colors: [Color] = switch state {
        case .listening, .speaking: [.accent, .warning, .accent, .accentText, .accent]
        case .heard: [.success]
        case .miss: [.warning]
        }
        return AngularGradient(colors: colors.count == 1 ? [colors[0], colors[0]] : colors, center: .center, angle: .degrees(angle))
    }
}
