import SwiftUI

/// The one record drawn on screen. It's a gauge, not a texture: its lit
/// grooves, from the label out, are the releases still in play.
struct GrooveDisc: View {
    var diameter: CGFloat
    /// Share of releases still in play, 0...1; nil draws no light.
    var lit: Double?
    /// The label turns at 7 s a turn, for "voice on" and loading.
    var spinning = false
    var label: Color = .accent
    /// A symbol on the label instead of its hole and tick, such as the
    /// barcode on Start or the check on Added.
    var symbol: String?
    var labelScale: CGFloat = 0.3
    var turn: Double = 7

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle().fill(Color.vinyl)
            GrooveRings(from: 0.3, to: 0.95).stroke(Color.groove.opacity(0.8), lineWidth: max(1, diameter / 220))
            if let lit {
                GrooveRings(from: 0.316, to: 0.316 + (0.95 - 0.316) * min(max(lit, 0), 1))
                    .stroke(Color.accentText.opacity(0.6), lineWidth: max(1, diameter / 220))
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.4), value: lit)
            }
            Circle().fill(AngularGradient(
                stops: [
                    .init(color: .clear, location: 0.06), .init(color: .white.opacity(0.11), location: 0.12),
                    .init(color: .clear, location: 0.2), .init(color: .clear, location: 0.5),
                    .init(color: .white.opacity(0.08), location: 0.62), .init(color: .clear, location: 0.7),
                ],
                center: .center, angle: .degrees(30 - 90)
            ))
            Circle().strokeBorder(.white.opacity(0.09), lineWidth: 1)
            TimelineView(.animation(paused: !spinning || reduceMotion)) { context in
                let angle = spinning && !reduceMotion
                    ? context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: turn) / turn * 360
                    : 0
                DiscLabel(color: label, symbol: symbol)
                    .frame(width: diameter * labelScale, height: diameter * labelScale)
                    .rotationEffect(.degrees(symbol == nil ? angle : 0))
            }
        }
        .frame(width: diameter, height: diameter)
        .compositingGroup()
        .shadow(color: .black.opacity(0.42), radius: diameter / 9, y: diameter / 9)
        .accessibilityHidden(true)
    }
}

private struct DiscLabel: View {
    let color: Color
    let symbol: String?

    var body: some View {
        GeometryReader { proxy in
            let d = proxy.size.width
            ZStack {
                Circle().fill(color)
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: d * 0.36, weight: .semibold))
                        .foregroundStyle(Color.onAccent)
                } else {
                    Circle().fill(Color.bgBase).frame(width: d * 0.08, height: d * 0.08)
                    Capsule().fill(Color.onAccent.opacity(0.5))
                        .frame(width: 3, height: d * 0.2)
                        .offset(y: -d * 0.3)
                }
            }
        }
    }
}

/// Concentric rings between two fractions of the radius, one every 3.2 %.
/// `to` animates, so the light moves ring by ring.
nonisolated struct GrooveRings: Shape {
    var from: Double
    var to: Double

    var animatableData: Double {
        get { to }
        set { to = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let radius = min(rect.width, rect.height) / 2
        let center = CGPoint(x: rect.midX, y: rect.midY)
        var r = 0.027
        while r <= to {
            if r >= from {
                path.addEllipse(in: CGRect(x: center.x - radius * r, y: center.y - radius * r, width: 2 * radius * r, height: 2 * radius * r))
            }
            r += 0.032
        }
        return path
    }
}

#Preview {
    VStack(spacing: 30) {
        GrooveDisc(diameter: 220, lit: 1, spinning: true)
        GrooveDisc(diameter: 160, lit: 0.3)
        GrooveDisc(diameter: 120, symbol: "barcode.viewfinder", labelScale: 0.36)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Color.bgBase)
}
