import SwiftUI

/// The floating Liquid Glass bar in the thumb zone. The system draws the
/// glass, so it adapts to Reduce Transparency and Increase Contrast.
struct GlassDock<Content: View>: View {
    /// Two actions side by side go one above the other at accessibility sizes.
    var stacks = false
    @ViewBuilder let content: Content

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = stacks && typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Space.s2)) : AnyLayout(HStackLayout(spacing: Space.s2))
        GlassEffectContainer {
            layout { content }
                .padding(Space.s2)
                .frame(minHeight: Size.dock)
                .glassEffect(.regular.interactive(), in: .rect(cornerRadius: Radius.xl, style: .continuous))
        }
        .floatShadow()
    }
}

extension View {
    /// Pins `bar` above the bottom edge, 12 pt from the sides, with the
    /// content above it scrolling under a fade.
    func dock<Bar: View>(@ViewBuilder _ bar: () -> Bar) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            bar()
                .padding(.horizontal, Space.s3)
                .padding(.bottom, Space.s1)
                .background(alignment: .bottom) { BottomFade().padding(.bottom, -60) }
        }
    }
}

/// Content scrolling under the dock fades into the ground.
struct BottomFade: View {
    var height: CGFloat = 170

    var body: some View {
        LinearGradient(stops: [.init(color: Color.bgBase.opacity(0), location: 0), .init(color: .bgBase, location: 0.62)], startPoint: .top, endPoint: .bottom)
            .frame(height: height)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The big count of releases, with the drop it just took ("−30").
struct CountHero: View {
    let count: Int
    var unit = "releases left"
    /// Releases the last answer removed; shown as a pill beside the unit.
    var delta: Int?
    var dimmed = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            HeroNumber(count: count)
                .foregroundStyle(dimmed ? Color.textTertiary : .textPrimary)
                .contentTransition(reduceMotion ? .identity : .numericText(countsDown: true))
            HStack(spacing: 10) {
                Text(unit).font(.count).foregroundStyle(.textSecondary)
                if let delta, delta > 0 {
                    Text("\u{2212}\(delta)")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.success)
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(Color.successSoft, in: .capsule)
                        .transition(.opacity.combined(with: .scale(scale: 0.8)))
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(count) \(unit)")
        .accessibilityAddTraits(.updatesFrequently)
    }
}

/// The 120 pt count, trimmed to the design's 96 pt line so the unit sits
/// right under the digits.
struct HeroNumber: View {
    let count: Int
    @ScaledMetric(relativeTo: .largeTitle) private var trim: CGFloat = 24

    var body: some View {
        Text(count, format: .number)
            .displayFont(.countHero)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .padding(.vertical, -min(trim, 38))
    }
}
