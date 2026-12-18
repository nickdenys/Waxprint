import SwiftUI

/// Asks one question at a time until one release is left, then shows the
/// evidence; shows the remaining releases side by side when nothing left to ask
/// tells them apart.
struct NarrowingView: View {
    let results: [SearchResult]

    @Environment(AppModel.self) private var model
    @State private var engine: NarrowingEngine
    @State private var loading = true
    @State private var error: String?

    /// Full details (runouts, plants, colors) load only for this many or fewer (ADR 4).
    static let detailLimit = 30

    init(results: [SearchResult]) {
        self.results = results
        _engine = State(initialValue: NarrowingEngine(candidates: results.map { Candidate(summary: $0) }))
    }

    var body: some View {
        Group {
            if loading {
                ProgressView("Loading \(results.count) releases…")
            } else if let match = engine.match {
                ResultView(candidate: match, steps: engine.steps)
            } else if let question = engine.nextQuestion() {
                QuestionView(question: question, remaining: engine.candidates.count) { answer in
                    withAnimation {
                        if let answer { engine.answer(question, with: answer) } else { engine.skip(question) }
                    }
                }
                .id(question)
            } else {
                ComparisonView(engine: engine)
            }
        }
        .navigationTitle(loading || engine.match != nil ? "" : "\(engine.candidates.count) left")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            if let error { Text(error).font(.footnote).foregroundStyle(.red).padding() }
        }
        .task { await loadDetails() }
    }

    private func loadDetails() async {
        guard loading else { return }
        defer { loading = false }
        guard let discogs = model.discogs, results.count <= Self.detailLimit else { return }
        var releases: [Release] = []
        await withTaskGroup(of: Release?.self) { group in
            for result in results {
                group.addTask { try? await discogs.release(id: result.id) }
            }
            for await release in group { if let release { releases.append(release) } }
        }
        if releases.count < results.count {
            error = "Couldn't load \(results.count - releases.count) of the releases. Their questions use search data only."
        }
        engine.attach(releases)
    }
}

private struct QuestionView: View {
    let question: NarrowingEngine.Question
    let remaining: Int
    /// The chosen option, or nil for "I can't tell".
    let onAnswer: (String?) -> Void

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            Text(question.detail.prompt)
                .font(.title2.weight(.semibold))
                .multilineTextAlignment(.center)
            Spacer()
            VStack(spacing: 12) {
                ForEach(question.options, id: \.self) { option in
                    Button { onAnswer(option) } label: {
                        Text(option).font(.title3.weight(.medium)).frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                }
                Button { onAnswer(nil) } label: {
                    Text("I can't tell").font(.title3).frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
            }
        }
        .padding()
    }
}

private struct ResultView: View {
    let candidate: Candidate
    let steps: [NarrowingEngine.Step]

    @Environment(\.openURL) private var openURL

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    AsyncImage(url: candidate.summary.thumbURL) { $0.resizable().scaledToFit() } placeholder: {
                        Image(systemName: "record.circle").font(.system(size: 64)).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: 200)
                    Text(candidate.summary.title).font(.title3.weight(.semibold))
                    Text(ReleaseFacts(candidate: candidate).lines.joined(separator: "\n"))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Button("Open in Discogs", systemImage: "arrow.up.forward.app") { openURL(candidate.summary.discogsURL) }
            } header: {
                Text("Match")
            }
            if !steps.isEmpty {
                Section("Why this release") {
                    ForEach(steps, id: \.self) { step in
                        LabeledContent(step.detail.summary, value: step.answer)
                    }
                }
            }
        }
    }
}

/// The releases still left, with the details that differ between them.
private struct ComparisonView: View {
    let engine: NarrowingEngine

    @Environment(\.openURL) private var openURL

    var body: some View {
        List {
            Section {
                ForEach(engine.candidates) { candidate in
                    Button { openURL(candidate.summary.discogsURL) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(candidate.summary.title).font(.headline).foregroundStyle(.primary)
                            Text((ReleaseFacts(candidate: candidate).lines + ["Discogs release \(candidate.id)"]).joined(separator: "\n"))
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .tint(.primary)
                }
            } header: {
                Text("Nothing left to ask tells these apart")
            } footer: {
                Text("Compare them on Discogs and pick yours. Their notes often say what differs.")
            }
            if !engine.steps.isEmpty {
                Section("Your answers") {
                    ForEach(engine.steps, id: \.self) { step in
                        LabeledContent(step.detail.summary, value: step.answer)
                    }
                }
            }
        }
    }
}

/// Country, year, label, catalog number, format, and plant, one per line.
private struct ReleaseFacts {
    let candidate: Candidate

    var lines: [String] {
        let s = candidate.summary
        let year: String? = candidate.release?.year.map(String.init) ?? s.year
        let place: [String] = [candidate.release?.country ?? s.country, year].compactMap { $0 }.filter { !$0.isEmpty }
        let label: String? = candidate.labels.first.map { name in
            candidate.catalogNumbers.first.map { "\(name) – \($0)" } ?? name
        }
        let plant: String? = (candidate.release?.companies ?? []).first { $0.role == "Pressed By" }?.name
        var lines: [String] = []
        if !place.isEmpty { lines.append(place.joined(separator: " · ")) }
        if let label { lines.append(label) }
        if !candidate.features.isEmpty { lines.append(candidate.features.joined(separator: ", ")) }
        if let plant { lines.append("Pressed by \(plant)") }
        return lines
    }
}
