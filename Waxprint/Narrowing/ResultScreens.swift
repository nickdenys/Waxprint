import SwiftUI

/// One release left: the record out of its sleeve, how the count fell, its
/// facts, and the evidence. Stateless.
struct MatchScreen: View {
    let candidate: Candidate
    let steps: [NarrowingEngine.Step]
    /// Releases at the start of narrowing.
    let start: Int
    var onAdd: () -> Void = {}

    @Environment(\.openURL) private var openURL
    @Environment(\.startOver) private var startOver
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var out = false

    private var info: ReleaseInfo { ReleaseInfo(candidate: candidate) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                hero.padding(.horizontal, 10)
                VStack(alignment: .leading, spacing: Space.s1) {
                    Label("It\u{2019}s this one", systemImage: "checkmark.seal")
                        .kicker().foregroundStyle(.success)
                    Text(info.title).displayFont(.questionDisplay).foregroundStyle(.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    if let artist = info.artist { Text(artist).font(.questionHint).foregroundStyle(.textSecondary) }
                }
                .padding(.horizontal, Space.s1)
                .padding(.top, Space.s5)
                AnswerFunnel(start: start, steps: steps).padding(.top, Space.s6)
                FactGrid(info: info).padding(.top, Space.s5)
                if !steps.isEmpty {
                    EvidenceList(title: "Why this release", steps: steps).padding(.top, Space.s6)
                }
            }
            .padding(.horizontal, Space.s4)
            .padding(.bottom, Space.s4)
        }
        .background { CoverBackdrop(url: candidate.summary.coverURL) }
        .dock {
            GlassDock(stacks: true) {
                Button("Add to collection", systemImage: "plus", action: onAdd).buttonStyle(.cta)
                Button { openURL(candidate.summary.discogsURL) } label: {
                    HStack(spacing: Space.s2) { Text("Discogs"); Image(systemName: "arrow.up.forward").font(.body.weight(.semibold)) }
                }
                .buttonStyle(.ctaQuiet)
                .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: false)
                .accessibilityLabel("Open in Discogs")
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { startOver() } label: {
                    HStack(spacing: Space.s2) { Text("Next record"); Image(systemName: "arrow.right") }
                        .font(.headline).foregroundStyle(.textPrimary).padding(.horizontal, Space.s2)
                }
            }
        }
        .sensoryFeedback(.success, trigger: candidate.id)
        .onAppear {
            if reduceMotion { out = true } else {
                withAnimation(.spring(duration: 0.5, bounce: 0.2).delay(0.15)) { out = true }
            }
        }
    }

    /// The record slides out of its sleeve until about two thirds of it shows.
    private var hero: some View {
        ZStack(alignment: .leading) {
            GrooveDisc(diameter: 188, lit: 0, spinning: true)
                .offset(x: out ? 132 : 6)
            CoverArt(url: candidate.summary.coverURL, size: 200, title: info.title)
                .shadow(color: .black.opacity(0.5), radius: 25, y: 24)
        }
        .frame(height: 200)
        .padding(.top, Space.s3)
        .accessibilityHidden(true)
    }
}

/// How the count fell: 42 vinyl → 12 Black → 3 UK → 1 Runout A2.
struct AnswerFunnel: View {
    let start: Int
    let steps: [NarrowingEngine.Step]

    @Environment(\.dynamicTypeSize) private var typeSize

    private var stages: [(count: Int, label: String)] {
        var left = start
        var out = [(start, "vinyl")]
        for step in steps where !step.removed.isEmpty {
            left -= step.removed.count
            out.append((left, Self.label(step)))
        }
        return out
    }

    var body: some View {
        let stages = stages
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: Space.s2) {
                    ForEach(stages.indices, id: \.self) { i in
                        HStack(alignment: .firstTextBaseline, spacing: Space.s3) {
                            Text("\(stages[i].count)").font(.countStep).foregroundStyle(i == stages.count - 1 ? Color.success : .textPrimary)
                            Text(stages[i].label).font(.footnote.weight(.medium)).foregroundStyle(.textSecondary)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ViewThatFits(in: .horizontal) {
                    row(stages)
                    ScrollView(.horizontal, showsIndicators: false) { row(stages) }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, Space.s3)
        .surface()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(stages.enumerated().map { i, s in i == 0 ? "\(s.count) vinyl releases" : "\(s.label) left \(s.count)" }.joined(separator: ", "))
    }

    private func row(_ stages: [(count: Int, label: String)]) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(stages.indices, id: \.self) { i in
                if i > 0 {
                    Image(systemName: "arrow.right").font(.footnote.weight(.semibold)).foregroundStyle(.textTertiary).padding(.top, 10)
                }
                VStack(spacing: 2) {
                    Text("\(stages[i].count)").font(.countStep).foregroundStyle(i == stages.count - 1 ? Color.success : .textPrimary)
                    Text(stages[i].label).font(.footnote.weight(.medium)).foregroundStyle(.textSecondary).lineLimit(1)
                }
                .frame(minWidth: 64)
                .frame(maxWidth: .infinity)
            }
        }
    }

    /// The answer as a short label: "Black", "UK", "Runout A", "no MPO".
    static func label(_ step: NarrowingEngine.Step) -> String {
        let detail = step.detail
        switch detail.kind {
        case .country: return Vocabulary.countryCode(step.answer) ?? step.answer
        case .runoutReading: return detail.side.map { "Runout \($0)" } ?? "Runout"
        default:
            guard let value = detail.value else { return step.answer }
            return step.answer == Detail.yes ? value : "no \(value)"
        }
    }
}

/// The release's facts, two to a row, codes in mono.
struct FactGrid: View {
    let info: ReleaseInfo

    var body: some View {
        VStack(spacing: Space.s2) {
            HStack(spacing: Space.s2) {
                FactCell(label: "Country", value: Vocabulary.countryCode(info.country) ?? "\u{2014}", spoken: info.country)
                FactCell(label: "Year", value: info.year ?? "\u{2014}")
            }
            if let catalogNumber = info.catalogNumber {
                FactCell(label: "Catalog number", value: catalogNumber, code: true, detail: info.label)
            } else if let label = info.label {
                FactCell(label: "Label", value: label)
            }
            HStack(alignment: .top, spacing: Space.s2) {
                if let format = info.format { FactCell(label: "Format", value: format, small: true) }
                if let plant = info.pressingPlant { FactCell(label: "Pressing plant", value: plant, small: true) }
            }
        }
    }
}

struct FactCell: View {
    let label: String
    let value: String
    var code = false
    var small = false
    var detail: String?
    var spoken: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            Text(label).font(.factLabel).foregroundStyle(.textSecondary)
            Text(value)
                .font(code ? .title2.monospaced().weight(.semibold) : small ? .body.weight(.semibold) : .factValue)
                .foregroundStyle(.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            if let detail { Text(detail).font(.footnote).foregroundStyle(.textSecondary) }
        }
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .topLeading)
        .padding(.horizontal, 14)
        .padding(.vertical, Space.s3)
        .surface(radius: Radius.md)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label), \(code ? spelledOut(value) : spoken ?? value)")
    }
}

/// Each question and the answer that kept the release in.
struct EvidenceList: View {
    let title: String
    let steps: [NarrowingEngine.Step]

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Text(title).kicker().foregroundStyle(.textSecondary).padding(.horizontal, Space.s1)
            VStack(spacing: 0) {
                ForEach(steps.indices, id: \.self) { i in
                    let step = steps[i]
                    HStack(alignment: .firstTextBaseline, spacing: Space.s3) {
                        Text(step.detail.summary).font(.subheadline).foregroundStyle(.textSecondary)
                        Spacer(minLength: Space.s2)
                        Text(step.detail.kind == .runoutReading ? step.answer.uppercased() : step.answer)
                            .font(step.detail.kind == .runoutReading ? .codeSmall : .subheadline.weight(.semibold))
                            .foregroundStyle(.textPrimary)
                            .multilineTextAlignment(.trailing)
                    }
                    .padding(.horizontal, Space.s4)
                    .padding(.vertical, Space.s3)
                    .accessibilityElement(children: .combine)
                    if i < steps.count - 1 { Divider().overlay(Color.lineHairline).padding(.leading, Space.s4) }
                }
            }
            .surface()
        }
    }
}

/// Details are loading: the record turns at 33⅓ while the count fills.
/// Also shown while Claude compares the notes of the `total` releases left.
struct LoadingScreen: View {
    let done: Int
    let total: Int
    /// The album, for the title pill.
    var album: (title: String, cover: URL?)?
    var comparingNotes = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Turntable(remaining: Double(total - done) / Double(max(total, 1)))
                    .frame(maxWidth: .infinity)
                    .padding(.top, Space.s8)
                VStack(alignment: .leading, spacing: Space.s2) {
                    Text(comparingNotes ? "Comparing Discogs notes" : "Loading release details").kicker().foregroundStyle(.textSecondary)
                    HStack(alignment: .firstTextBaseline, spacing: Space.s3) {
                        Text(comparingNotes ? total : done, format: .number).displayFont(.countHeroSmall).foregroundStyle(.textPrimary)
                            .contentTransition(reduceMotion ? .identity : .numericText())
                        Text(comparingNotes ? "releases left" : "of \(total)").font(.count).foregroundStyle(.textSecondary)
                    }
                    if !comparingNotes {
                        ProgressView(value: Double(done), total: Double(max(total, 1)))
                            .progressViewStyle(GrooveProgressStyle())
                            .padding(.top, 10)
                            .accessibilityLabel("Release details loaded")
                    }
                    Text(comparingNotes
                         ? "Nothing in Discogs\u{2019} details tells these apart, so Claude is reading their notes for something you can check."
                         : "This can take a minute. Details stay on this iPhone, so the next record from this album is quicker.")
                        .font(.body).foregroundStyle(.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 6)
                }
                .padding(.top, Space.s8)
                .padding(.horizontal, Space.s5)
            }
        }
        .background(Color.bgBase)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: done)
        .toolbar {
            if let album {
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: Space.s2) {
                        CoverArt(url: album.cover, size: 32, crop: true)
                        Text(album.title).font(.headline).lineLimit(1)
                    }
                    .padding(.trailing, Space.s2)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

private struct GrooveProgressStyle: ProgressViewStyle {
    func makeBody(configuration: Configuration) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.bgInset)
                Capsule().fill(Color.accent).frame(width: proxy.size.width * (configuration.fractionCompleted ?? 0))
            }
        }
        .frame(height: 6)
    }
}

/// The platter, the turning record and the tonearm.
private struct Turntable: View {
    let remaining: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle().fill(Color.bgSurface)
                .overlay(Circle().strokeBorder(Color.lineHairline, lineWidth: 1))
                .raisedShadow()
                .frame(width: 348, height: 348)
            TimelineView(.animation(paused: reduceMotion)) { context in
                // 33⅓ rpm: 1.8 s a turn.
                let angle = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.8) / 1.8 * 360
                GrooveDisc(diameter: 320, lit: remaining)
                    .rotationEffect(.degrees(angle))
            }
            Canvas { context, size in
                // Coordinates from the design, relative to the 348 pt platter at (21, 156).
                let o = CGPoint(x: size.width / 2 - 174, y: size.height / 2 - 174)
                func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: o.x + x - 21, y: o.y + y - 156) }
                var arm = Path()
                arm.move(to: p(352, 150)); arm.addLine(to: p(294.6, 383.3))
                context.stroke(arm, with: .color(.textSecondary), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                context.stroke(arm, with: .color(Color.textPrimary.opacity(0.5)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                var head = context
                head.translateBy(x: p(294.6, 383.3).x, y: p(294.6, 383.3).y)
                head.rotate(by: .degrees(13.8))
                head.fill(Path(roundedRect: CGRect(x: -9, y: -6, width: 18, height: 30), cornerRadius: 4), with: .color(.textSecondary))
                head.fill(Path(roundedRect: CGRect(x: -3, y: 20, width: 6, height: 8), cornerRadius: 2), with: .color(.accent))
                let pivot = p(352, 150)
                let base = Path(roundedRect: CGRect(x: p(338, 108).x, y: p(338, 108).y, width: 28, height: 22), cornerRadius: 6)
                context.fill(base, with: .color(.bgRaised)); context.stroke(base, with: .color(.lineStrong), lineWidth: 1.5)
                let hub = Path(ellipseIn: CGRect(x: pivot.x - 20, y: pivot.y - 20, width: 40, height: 40))
                context.fill(hub, with: .color(.bgRaised)); context.stroke(hub, with: .color(.lineStrong), lineWidth: 1.5)
                context.fill(Path(ellipseIn: CGRect(x: pivot.x - 7, y: pivot.y - 7, width: 14, height: 14)), with: .color(.textSecondary))
            }
            .frame(width: 390, height: 460)
            .allowsHitTesting(false)
        }
        .frame(width: 348, height: 360)
        .accessibilityHidden(true)
    }
}
