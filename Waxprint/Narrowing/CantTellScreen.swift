import SwiftUI

/// Two or more releases left that nothing more can separate: what differs
/// between them, so Nick can check his copy and pick. Two sit side by side;
/// three or more are a list of cards with each one's differences.
struct CantTellScreen: View {
    let candidates: [Candidate]
    let steps: [NarrowingEngine.Step]
    var onAdd: (Candidate) -> Void = { _ in }

    @Environment(\.openURL) private var openURL
    @Environment(\.startOver) private var startOver
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .title) private var headingSize: CGFloat = 30
    @State private var showSame = false

    private var differences: Differences { Differences(candidates) }

    var body: some View {
        let differences = differences
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(candidates.count) left \u{00B7} tied").kicker().foregroundStyle(.warning)
                    Text("Nothing left to ask tells these apart")
                        .font(.system(size: headingSize, weight: .bold)).foregroundStyle(.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text("Compare them with your copy and pick yours.").font(.subheadline).foregroundStyle(.textSecondary)
                }
                .padding(.horizontal, Space.s1)

                if candidates.count == 2 {
                    pair(differences).padding(.top, Space.s8)
                } else {
                    sameRow(differences.same, card: true).padding(.top, Space.s6)
                    VStack(spacing: Space.s3) {
                        ForEach(candidates.indices, id: \.self) { i in card(i, differences) }
                    }
                    .padding(.top, Space.s3)
                }
                if !steps.isEmpty {
                    EvidenceList(title: "Your answers", steps: steps).padding(.top, Space.s8)
                }
            }
            .padding(.horizontal, Space.s4)
            .padding(.bottom, Space.s4)
        }
        .background(Color.bgBase)
        // None of them may be Nick's copy: Next record leaves without adding.
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { startOver() } label: {
                    HStack(spacing: Space.s2) { Text("Next record"); Image(systemName: "arrow.right") }
                        .font(.headline).foregroundStyle(.textPrimary).padding(.horizontal, Space.s2)
                }
            }
        }
        .dock {
            if candidates.count == 2 {
                GlassDock(stacks: true) {
                    ForEach(candidates) { candidate in
                        Button { onAdd(candidate) } label: {
                            VStack(spacing: 0) {
                                Text("Add this one")
                                Text(name(candidate, differences)).font(.footnote.weight(.medium)).opacity(0.8)
                                    .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                            }
                        }
                        .buttonStyle(CTAButtonStyle(tall: true))
                        .accessibilityLabel("Add the \(name(candidate, differences)) copy to collection")
                    }
                }
            }
        }
    }

    // MARK: Two

    private func pair(_ differences: Differences) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(candidates) { candidate in
                        let info = ReleaseInfo(candidate: candidate)
                        VStack(alignment: .leading, spacing: 2) {
                            GeometryReader { proxy in
                                CoverArt(url: candidate.summary.coverURL, size: proxy.size.width, height: 140, title: info.title)
                            }
                            .frame(height: 140)
                            Text(name(candidate, differences)).font(.headline).foregroundStyle(.textPrimary).padding(.top, 10)
                            Text(info.line).font(.footnote).foregroundStyle(.textSecondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityElement(children: .combine)
                    }
                }
                Text("\u{2260}").font(.system(size: 24, weight: .bold)).foregroundStyle(.warning)
                    .frame(width: 48, height: 48)
                    .glassEffect(.regular, in: .circle)
                    .offset(y: -24)
                    .accessibilityHidden(true)
            }

            VStack(spacing: 0) {
                ForEach(differences.differing.indices, id: \.self) { i in
                    let row = differences.differing[i]
                    VStack(alignment: .leading, spacing: 6) {
                        Text(row.name).kicker().foregroundStyle(.textSecondary)
                        HStack(alignment: .top, spacing: 14) {
                            ForEach(row.values.indices, id: \.self) { j in
                                value(row.values[j], row: row).frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, Space.s3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    Divider().overlay(Color.lineHairline)
                }
                sameRow(differences.same, card: false)
            }
            .surface()
            .padding(.top, Space.s8)
            .accessibilityLabel("What differs")

            HStack(spacing: 14) {
                ForEach(candidates) { candidate in
                    Button { openURL(candidate.summary.discogsURL) } label: {
                        Label("\(shortName(candidate, differences)) on Discogs", systemImage: "arrow.up.forward")
                            .labelStyle(TrailingIcon())
                            .font(.headline)
                            .foregroundStyle(.accentText)
                            .frame(maxWidth: .infinity, minHeight: Size.tapMin)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, Space.s4)
        }
    }

    // MARK: Three or more

    private func card(_ i: Int, _ differences: Differences) -> some View {
        let candidate = candidates[i]
        let info = ReleaseInfo(candidate: candidate)
        return VStack(alignment: .leading, spacing: Space.s3) {
            HStack(spacing: Space.s3) {
                CoverArt(url: candidate.summary.thumbURL, size: Size.coverRow, crop: true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name(candidate, differences)).font(.headline).foregroundStyle(.textPrimary)
                    Text(info.line).font(.footnote).foregroundStyle(.textSecondary)
                }
            }
            ForEach(differences.differing.indices, id: \.self) { r in
                let row = differences.differing[r]
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.name).kicker().foregroundStyle(.textSecondary)
                    value(row.values[i], row: row)
                }
                .accessibilityElement(children: .combine)
            }
            HStack(spacing: Space.s2) {
                Button("Add this one", systemImage: "plus") { onAdd(candidate) }.buttonStyle(.cta)
                Button { openURL(candidate.summary.discogsURL) } label: {
                    HStack(spacing: Space.s2) { Text("Discogs"); Image(systemName: "arrow.up.forward") }
                }
                .buttonStyle(.ctaQuiet).fixedSize()
                .accessibilityLabel("Open \(name(candidate, differences)) in Discogs")
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface()
    }

    // MARK: Parts

    @ViewBuilder
    private func value(_ value: String?, row: Differences.Row) -> some View {
        if let value {
            if row.isCode {
                let unshared = Differences.unshared(value, among: row.values)
                HighlightedCode(value: value, marked: unshared)
            } else {
                Text(value).font(.body.weight(.semibold)).foregroundStyle(.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else {
            Text("Not listed").font(.body).foregroundStyle(.textTertiary)
        }
    }

    private func sameRow(_ same: [String], card: Bool) -> some View {
        Button { withAnimation { showSame.toggle() } } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: "checkmark").foregroundStyle(.success)
                Text(same.isEmpty ? "Nothing else is listed for all of them" : "Same on \(candidates.count == 2 ? "both" : "all"): \(same.joined(separator: ", "))")
                    .font(.subheadline).foregroundStyle(.textSecondary)
                    .lineLimit(showSame ? nil : 2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: showSame ? "chevron.up" : "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(.textSecondary)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 52)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .modifier(OptionalSurface(on: card))
        .accessibilityValue(showSame ? "Expanded" : "Collapsed")
    }

    /// The name that tells a release apart: the first plain fact only it
    /// has, such as its pressing plant.
    private func name(_ candidate: Candidate, _ differences: Differences) -> String {
        guard let (key, value) = naming(candidate, differences) else { return "Release \(candidate.id)" }
        return key == "year" ? "The \(value) one" : value
    }

    /// The name in a few words, for "Delta on Discogs".
    private func shortName(_ candidate: Candidate, _ differences: Differences) -> String {
        guard let (key, value) = naming(candidate, differences) else { return "#\(candidate.id)" }
        if key == "year" { return value }
        let words = (value.split(separator: ",").first ?? "").split(separator: " ")
        let count = ["The", "A", "An"].contains(words.first.map(String.init) ?? "") ? 2 : 1
        return words.prefix(count).joined(separator: " ")
    }

    private func naming(_ candidate: Candidate, _ differences: Differences) -> (String, String)? {
        let i = candidates.firstIndex(of: candidate) ?? 0
        let order = ["pressing plant", "label", "sleeve printer", "country", "year", "format"]
        for key in order {
            if let row = differences.differing.first(where: { $0.name == key }), let value = row.values[i],
               row.values.filter({ $0 == value }).count == 1 {
                return (key, value)
            }
        }
        return nil
    }
}

/// A runout with the words the others don't share marked.
struct HighlightedCode: View {
    let value: String
    let marked: Set<String>

    var body: some View {
        var text = AttributedString()
        for (i, word) in value.split(separator: " ").enumerated() {
            if i > 0 { text += AttributedString(" ") }
            var piece = AttributedString(String(word))
            if marked.contains(String(word)) {
                piece.foregroundColor = .accentText
                piece.backgroundColor = .accentSoft
            }
            text += piece
        }
        return Text(text)
            .font(.body.monospaced().weight(.semibold))
            .foregroundStyle(.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(spelledOut(value))
    }
}

private struct OptionalSurface: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on { content.surface() } else { content }
    }
}

struct TrailingIcon: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Space.s2) { configuration.title; configuration.icon }
    }
}
