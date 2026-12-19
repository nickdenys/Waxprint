import SwiftUI

/// Asks one question at a time until one release is left, then shows the
/// evidence; shows the remaining releases side by side when nothing left to ask
/// tells them apart.
struct NarrowingView: View {
    let results: [SearchResult]

    @Environment(AppModel.self) private var model
    @State private var engine: NarrowingEngine
    /// Releases whose details were requested, loaded or not; never retried.
    @State private var tried: Set<Int> = []
    @State private var progress: (done: Int, total: Int)?
    @State private var error: String?
    @State private var voice = Voice()
    @State private var heard: String?
    /// A runout reading that matched nothing gets one more listen, without
    /// speaking the question again.
    @State private var listenAgain: Turn?
    @AppStorage("voiceAnswers") private var voiceOn = true

    init(results: [SearchResult]) {
        self.results = results
        _engine = State(initialValue: NarrowingEngine(candidates: results.map { Candidate(summary: $0) }))
    }

    var body: some View {
        Group {
            if let progress {
                ProgressView(value: Double(progress.done), total: Double(progress.total)) {
                    Text("Loading details for \(progress.total) releases\u{2026}")
                } currentValueLabel: {
                    // About 50 a minute (ADR 4).
                    Text(progress.total > 40 ? "\(progress.done) of \(progress.total). This can take a minute." : "\(progress.done) of \(progress.total)")
                }
                .padding()
            } else if !pendingDetails.isEmpty {
                ProgressView()
            } else if let match = engine.match {
                ResultView(candidate: match, steps: engine.steps)
            } else if let question = engine.nextQuestion() {
                QuestionView(question: question, heard: heard) { answer in
                    withAnimation {
                        if let answer { engine.answer(question, with: answer) } else { engine.skip(question) }
                    }
                } onRunout: { typed in
                    withAnimation { engine.read(typed, side: question.detail.side, answering: question) }
                }
                .id(question)
                // One turn per step, so a repeated question is spoken again.
                .task(id: voiceOn ? turn(question) : nil) {
                    await converse(voiceOn ? question : nil, again: listenAgain == turn(question, again: false))
                }
            } else {
                ComparisonView(engine: engine)
            }
        }
        .navigationTitle(progress != nil || engine.match != nil ? "" : "\(engine.candidates.count) left")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            if let error { Text(error).font(.footnote).foregroundStyle(.red).padding() }
        }
        .toolbar {
            // Also on the match and comparison screens: a wrong tap often ends there.
            if engine.canGoBack {
                Button("Previous question", systemImage: "arrow.uturn.backward") {
                    listenAgain = nil
                    withAnimation { engine.goBack() }
                }
            }
            Button(voiceOn ? "Voice on" : "Voice off", systemImage: voiceOn ? "mic.fill" : "mic.slash") {
                voiceOn.toggle()
                if !voiceOn { voice.finish() }
            }
        }
        .task(id: pendingDetails) { await loadDetails(pendingDetails) }
        .onDisappear { voice.finish() }
    }

    private struct Turn: Hashable {
        let question: NarrowingEngine.Question
        let step: Int
        var again = false
    }

    private func turn(_ question: NarrowingEngine.Question) -> Turn {
        turn(question, again: listenAgain == turn(question, again: false))
    }

    private func turn(_ question: NarrowingEngine.Question, again: Bool) -> Turn {
        Turn(question: question, step: engine.steps.count, again: again)
    }

    /// Speaks the question, then listens and answers it from what Nick says.
    /// The buttons keep working throughout; a tap cancels this turn. `again`
    /// listens once more without speaking, keeping what was heard on screen.
    private func converse(_ question: NarrowingEngine.Question?, again: Bool = false) async {
        if !again { heard = nil }
        guard let question else { return }
        if !again { await voice.speak(question.detail.prompt) }
        guard !Task.isCancelled else { return }
        let side = question.detail.side
        let vocabulary = RunoutMatcher.vocabulary(side: side, candidates: engine.candidates)
        // Reading a runout takes longer, with pauses while tilting the record.
        let reading = question.detail.kind == .runout || question.detail.kind == .runoutReading
        let pause: Duration = reading ? .seconds(3) : .seconds(1.5)
        let said: String
        do {
            said = try await voice.listen(vocabulary: vocabulary, pause: pause)
        } catch {
            guard !Task.isCancelled else { return }
            heard = (error as? VoiceError)?.localizedDescription ?? "Voice answers aren\u{2019}t available right now. Tap your answers."
            return
        }
        guard !Task.isCancelled, !said.isEmpty else { return }
        heard = "Heard \u{201C}\(said)\u{201D}"
        withAnimation {
            switch SpokenAnswer.parse(said, options: question.options) {
            case .option(let answer): engine.answer(question, with: answer)
            case .cantTell: engine.skip(question)
            case nil:
                // A whole runout read out loud answers a runout question too.
                if reading, engine.read(said, side: side, answering: question) { return }
                guard reading else {
                    heard = "Didn\u{2019}t catch an answer in \u{201C}\(said)\u{201D}. Tap one instead."
                    return
                }
                heard = "\u{201C}\(said)\u{201D} doesn\u{2019}t match any runout closely. Read it again, or type it."
                if !again { listenAgain = turn(question, again: false) }
            }
        }
    }

    /// Releases to load details for now: the engine wants them (few enough
    /// left, or nothing left to ask from search data) and they weren't tried.
    private var pendingDetails: [Int] {
        guard engine.needsDetails else { return [] }
        return engine.candidates.filter { $0.release == nil && !tried.contains($0.id) }.map(\.id)
    }

    private func loadDetails(_ ids: [Int]) async {
        guard !ids.isEmpty else { return }
        guard let discogs = model.discogs else { tried.formUnion(ids); return }
        error = nil
        progress = (0, ids.count)
        defer { progress = nil }
        var releases: [Release] = []
        await withTaskGroup(of: Release?.self) { group in
            for id in ids {
                group.addTask { try? await discogs.release(id: id) }
            }
            for await release in group {
                if let release { releases.append(release) }
                progress?.done += 1
            }
        }
        guard !Task.isCancelled else { return }
        if releases.count < ids.count {
            error = "Couldn't load \(ids.count - releases.count) of the releases. Their questions use search data only."
        }
        // Marked only now: changing pendingDetails earlier would cancel this load.
        tried.formUnion(ids)
        engine.attach(releases)
    }
}

private struct QuestionView: View {
    let question: NarrowingEngine.Question
    /// What voice recognition heard, or why it isn't listening.
    let heard: String?
    /// The chosen option, or nil for "I can't tell".
    let onAnswer: (String?) -> Void
    /// A runout Nick typed; returns false when it matches no release.
    let onRunout: (String) -> Bool

    @State private var typed = ""
    @State private var noMatch = false
    @FocusState private var typing: Bool

    private var hasTyped: Bool { !typed.trimmingCharacters(in: .whitespaces).isEmpty }

    private func checkRunout() {
        guard hasTyped else { return }
        typing = false
        noMatch = !onRunout(typed)
    }

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            Text(question.detail.prompt)
                .font(.title2.weight(.semibold))
                .multilineTextAlignment(.center)
            if let heard {
                Text(heard).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            Spacer()
            if question.detail.kind == .runout || question.detail.kind == .runoutReading {
                let or = question.options.isEmpty ? "Type" : "Or type"
                VStack(alignment: .leading, spacing: 8) {
                    TextField(question.detail.side.map { "\(or) the side \($0) runout" } ?? "\(or) the runout", text: $typed)
                        .textFieldStyle(.roundedBorder)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .submitLabel(.go)
                        .focused($typing)
                        .onSubmit(checkRunout)
                        .onChange(of: typed) { noMatch = false }
                    if noMatch {
                        Text("That doesn\u{2019}t match any release\u{2019}s runout closely enough.")
                            .font(.footnote).foregroundStyle(.red)
                    }
                    // Only once something is typed with Yes/No on screen, so
                    // there is one main button at a time.
                    if question.options.isEmpty || hasTyped {
                        Button(action: checkRunout) {
                            Text("Check runout").font(.title3.weight(.medium)).frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(!hasTyped)
                    }
                }
            }
            // Countries can be 50 options; those scroll.
            ViewThatFits(in: .vertical) {
                answers
                ScrollView { answers }.scrollBounceBehavior(.basedOnSize)
            }
        }
        .padding()
    }

    private var answers: some View {
        VStack(spacing: 12) {
            ForEach(question.options, id: \.self) { option in
                let button = Button { onAnswer(option) } label: {
                    Text(option).font(.title3.weight(.medium)).frame(maxWidth: .infinity, minHeight: 44)
                }
                // A typed runout makes "Check runout" the main button.
                if hasTyped { button.buttonStyle(.bordered) } else { button.buttonStyle(.borderedProminent) }
            }
            Button { onAnswer(nil) } label: {
                Text("I can't tell").font(.title3).frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
        }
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
                NavigationLink { AddToCollectionView(candidate: candidate) } label: {
                    Label("Add to collection", systemImage: "plus.circle")
                }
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
                    NavigationLink { AddToCollectionView(candidate: candidate) } label: {
                        Label("Add this one to collection", systemImage: "plus.circle")
                    }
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
