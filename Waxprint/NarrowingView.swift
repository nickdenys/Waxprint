import SwiftUI

/// Asks one question at a time until one release is left, then shows the
/// match; shows the remaining releases side by side when nothing left to ask
/// tells them apart. Drives the stateless Groove screens and the voice turn.
struct NarrowingView: View {
    let results: [SearchResult]
    /// The album being narrowed, for the loading screen's title pill.
    var album: (title: String, cover: URL?)?

    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverOn
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.startOver) private var startOver
    @State private var engine: NarrowingEngine
    /// Releases whose details were requested, loaded or not; never retried.
    @State private var tried: Set<Int> = []
    @State private var progress: (done: Int, total: Int)?
    @State private var error: String?
    @State private var voice = Voice()
    @AppStorage("voiceAnswers") private var voiceSetting = true
    /// With VoiceOver running, the app doesn't speak, and listens only once
    /// Nick turns voice on here.
    @State private var voiceOverListens = false
    @State private var phase: VoicePhase = .off
    @State private var spokenUpTo: Int?
    /// The answer that just landed (nil inside for I can't tell), held for a moment.
    @State private var landed: String??
    /// The count shown during that hold.
    @State private var heldLeft: Int?
    @State private var delta: Int?
    @State private var runout = RunoutEntry()
    /// A runout reading that matched nothing gets one more listen.
    @State private var listenedAgain = false
    @State private var conversation: Task<Void, Never>?
    /// The hold before an answer reaches the engine; going back cancels it.
    @State private var holding: Task<Void, Never>?
    /// Listening failed once: stop speaking questions, and keep showing why.
    @State private var voiceFailure: VoicePhase?
    /// What Nick has said so far in this listen.
    @State private var liveWords = ""
    @State private var forward = true
    @State private var adding: Candidate?

    init(results: [SearchResult], album: (title: String, cover: URL?)? = nil) {
        self.results = results
        self.album = album
        _engine = State(initialValue: NarrowingEngine(candidates: results.map { Candidate(summary: $0) }))
    }

    private var atResult: Bool {
        progress == nil && pendingDetails.isEmpty && !pendingNotes && (engine.match != nil || engine.nextQuestion() == nil)
    }

    private var voiceOn: Bool { voiceOverOn ? voiceOverListens : voiceSetting }
    private var handoff: Animation { reduceMotion ? .easeInOut(duration: 0.15) : .spring(duration: 0.35, bounce: 0.15) }

    var body: some View {
        Group {
            if let progress {
                LoadingScreen(done: progress.done, total: progress.total, album: album)
            } else if !pendingDetails.isEmpty {
                LoadingScreen(done: 0, total: pendingDetails.count, album: album)
            } else if pendingNotes {
                LoadingScreen(done: 0, total: engine.candidates.count, album: album, comparingNotes: true)
            } else if let match = engine.match {
                MatchScreen(candidate: match, steps: engine.steps, start: results.count) { adding = match }
            } else if let question = engine.nextQuestion() {
                QuestionScreen(
                    question: question, left: engine.candidates.count, start: results.count, keeps: engine.keeps,
                    phase: phase, liveWords: liveWords, spokenUpTo: spokenUpTo, landed: landed, heldLeft: heldLeft, delta: delta,
                    runout: $runout, canGoBack: engine.canGoBack, step: turnKey.hashValue, forward: forward,
                    onAnswer: { land(question, $0) },
                    onRunout: { submitRunout(question, heard: false) },
                    onBack: goBack,
                    onToggleVoice: toggleVoice,
                    onStatus: { statusTapped(question) }
                )
            } else {
                CantTellScreen(candidates: engine.candidates, steps: engine.steps) { adding = $0 }
            }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .top) {
            if let error { Banner(.warning, Text(error)).padding(.horizontal, Space.s4) }
        }
        // On Match and Can't tell apart, back goes to the last question.
        .navigationBarBackButtonHidden(atResult && engine.canGoBack)
        .toolbar {
            if atResult, engine.canGoBack {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Back to the last question", systemImage: "chevron.backward", action: goBack)
                }
            }
            // Results have Next record there instead.
            if !atResult {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Stop and go to Start", systemImage: "xmark") { startOver() }
                }
            }
        }
        .sheet(item: $adding) { AddToCollectionView(candidate: $0) }
        .task(id: pendingDetails) { await loadDetails(pendingDetails) }
        .task(id: pendingNotes) { if pendingNotes { await compareNotes() } }
        .onChange(of: turnKey, initial: true) { newTurn() }
        .onChange(of: voiceOverOn) { newTurn() }
        .onDisappear {
            conversation?.cancel()
            holding?.cancel()
            voice.finish()
        }
    }

    // MARK: Voice turn

    /// One turn per step, so a repeated question is spoken again.
    private struct TurnKey: Hashable {
        let question: NarrowingEngine.Question?
        let left: Int
        let steps: Int
    }

    private var turnKey: TurnKey {
        let asking = progress == nil && pendingDetails.isEmpty && engine.match == nil
        return TurnKey(question: asking ? engine.nextQuestion() : nil, left: engine.candidates.count, steps: engine.steps.count)
    }

    private func newTurn() {
        runout = RunoutEntry()
        listenedAgain = false
        startTurn(speak: true)
    }

    private func startTurn(speak: Bool) {
        conversation?.cancel()
        voice.stopSpeaking()
        spokenUpTo = nil
        guard let question = turnKey.question else { return }
        if let voiceFailure, !voiceOverOn {
            phase = voiceFailure
            return
        }
        guard voiceOn else {
            phase = .off
            if voiceOverOn { AccessibilityNotification.Announcement(question.detail.prompt).post() }
            return
        }
        conversation = Task { await converse(question, speak: speak) }
    }

    /// Speaks the question, then listens and answers it from what Nick says.
    /// Taps keep working throughout and end the turn.
    private func converse(_ question: NarrowingEngine.Question, speak: Bool) async {
        if speak {
            phase = .speaking
            spokenUpTo = 0
            if voiceOverOn {
                // Listening starts only after VoiceOver finishes, or it hears itself.
                await announce(question.detail.prompt)
            } else {
                await voice.speak(question.detail.prompt) { spokenUpTo = $0 }
            }
            spokenUpTo = nil
        }
        guard !Task.isCancelled else { return }
        let side = question.detail.side
        let vocabulary = RunoutMatcher.vocabulary(side: side, candidates: engine.candidates)
        // Reading a runout takes longer, with pauses while tilting the record.
        let reading = question.detail.kind == .runout || question.detail.kind == .runoutReading
        let said: String
        liveWords = ""
        do {
            said = try await voice.listen(source: "Question: \(question.detail.kind)", vocabulary: vocabulary, pause: reading ? .seconds(3) : .seconds(1.5)) {
                if !Task.isCancelled { phase = .listening }
            } onWords: { words in
                // Stops once an answer landed or a tap ended the turn.
                guard phase == .listening else { return }
                liveWords = words
                // A runout being read fills its field as it's said.
                if question.detail.kind == .runoutReading { runout.text = words.uppercased() }
                // A clear answer lands at once, without waiting for Nick to
                // stop talking; landing ends the turn, which closes the mic.
                // Runouts take pauses while reading, so they wait.
                guard !reading, let answer = SpokenAnswer.parse(words, options: question.options, partial: true) else { return }
                land(question, answer.option)
                phase = .heard(words)
            }
        } catch {
            guard !Task.isCancelled else { return }
            let failure: VoicePhase = if case VoiceError.noMicrophone = error { .unavailable(nil) } else { .unavailable(error.localizedDescription) }
            voiceFailure = failure
            phase = failure
            return
        }
        guard !Task.isCancelled else { return }
        guard !said.isEmpty else { phase = .missed(""); return }

        if question.detail.kind == .runoutReading {
            if SpokenAnswer.parse(said, options: []) == .cantTell {
                phase = .heard(said)
                land(question, nil, cancelTurn: false)
                return
            }
            runout.text = said.uppercased()
            submitRunout(question, heard: true)
            return
        }
        switch SpokenAnswer.parse(said, options: question.options) {
        case .option(let answer):
            phase = .heard(said)
            land(question, answer, cancelTurn: false)
        case .cantTell:
            phase = .heard(said)
            land(question, nil, cancelTurn: false)
        case nil:
            // A whole runout read out loud answers a runout question too.
            if reading, let fits = RunoutMatcher.match(said, side: side, candidates: engine.candidates) {
                phase = .heard(said)
                hold(question, left: fits.count, for: .milliseconds(900)) { _ = engine.read(said, side: side, answering: question) }
            } else {
                phase = .missed(said)
            }
        }
    }

    // MARK: Answers

    /// The answer fills with accent at once; the engine takes it after a
    /// 400 ms hold, then the next question rises in.
    private func land(_ question: NarrowingEngine.Question, _ option: String?, cancelTurn: Bool = true) {
        guard landed == nil, heldLeft == nil else { return }
        if cancelTurn { stopTurn() }
        landed = .some(option)
        hold(question, left: option.flatMap { engine.keeps[$0] } ?? engine.candidates.count, for: .milliseconds(400)) {
            if let option { engine.answer(question, with: option) } else { engine.skip(question) }
        }
    }

    /// A tap ends the voice turn: stop talking and close the microphone.
    private func stopTurn() {
        conversation?.cancel()
        voice.stopSpeaking()
        if phase == .speaking || phase == .listening { phase = .idle }
    }

    /// Shows `left` for `duration`, then applies `change` with the hand-off,
    /// unless going back or leaving cancelled it, or `question` was replaced.
    private func hold(_ question: NarrowingEngine.Question, left: Int, for duration: Duration, then change: @escaping () -> Void) {
        let before = engine.candidates.count
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.4)) {
            heldLeft = left
            delta = left < before ? before - left : nil
        }
        holding?.cancel()
        holding = Task {
            do { try await Task.sleep(for: duration) } catch { return }
            guard engine.nextQuestion() == question else { return }
            withAnimation(handoff) {
                forward = true
                change()
                landed = nil
                heldLeft = nil
            }
        }
    }

    /// Checks a typed or read runout against the releases left (ADR 5).
    private func submitRunout(_ question: NarrowingEngine.Question, heard: Bool) {
        let text = runout.text.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, heldLeft == nil else { return }
        let side = question.detail.side
        guard let fits = RunoutMatcher.match(text, side: side, candidates: engine.candidates) else {
            runout.failed = true
            runout.unmatched = unmatchedWords(text, side: side)
            if heard {
                phase = .missed(text)
                // One more listen, without speaking the question again.
                if !listenedAgain {
                    listenedAgain = true
                    startTurn(speak: false)
                }
            }
            return
        }
        if !heard { stopTurn() }
        runout.failed = false
        if heard { phase = .heard(text) }
        hold(question, left: fits.count, for: .milliseconds(heard ? 900 : 400)) {
            _ = engine.read(text, side: side, answering: question)
        }
    }

    /// Words of a reading that none of the releases left has in that side's runout.
    private func unmatchedWords(_ text: String, side: String?) -> Set<String> {
        let known = engine.candidates.compactMap(\.release).reduce(into: Set<String>()) { known, release in
            for variant in DetailTable.runoutsBySide(release)[side] ?? [] { known.formUnion(variant) }
        }
        return Set(text.uppercased().split(separator: " ").map(String.init).filter { $0.count >= 2 && !known.contains($0) })
    }

    private func goBack() {
        holding?.cancel()
        conversation?.cancel()
        voice.stopSpeaking()
        withAnimation(handoff) {
            forward = false
            engine.goBack()
            delta = nil
            landed = nil
            heldLeft = nil
        }
    }

    /// Posts `text` to VoiceOver and returns once it has been read, or after 10 seconds.
    private func announce(_ text: String) async {
        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                for await _ in NotificationCenter.default.notifications(named: UIAccessibility.announcementDidFinishNotification) { return }
            }
            group.addTask { try? await Task.sleep(for: .seconds(10)) }
            AccessibilityNotification.Announcement(text).post()
            await group.next()
            group.cancelAll()
        }
    }

    private func toggleVoice() {
        if voiceOverOn { voiceOverListens.toggle() } else { voiceSetting.toggle() }
        if voiceOn {
            startTurn(speak: true)
        } else {
            conversation?.cancel()
            voice.finish()
            phase = .off
        }
    }

    private func statusTapped(_ question: NarrowingEngine.Question) {
        switch phase {
        case .speaking:
            // Skips the rest of the question; the turn goes on to listen.
            voice.stopSpeaking()
        case .listening:
            conversation?.cancel()
            voice.finish()
            phase = .idle
        case .heard, .missed, .idle:
            startTurn(speak: false)
        case .off, .unavailable:
            break
        }
    }

    // MARK: Details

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
            error = "Couldn\u{2019}t load \(ids.count - releases.count) of the releases. Their questions use search data only."
        }
        // Marked only now: changing pendingDetails earlier would cancel this load.
        tried.formUnion(ids)
        engine.attach(releases)
    }

    // MARK: Notes

    /// Nothing left to ask would end on Can't tell apart: Claude compares
    /// the notes first, if there's a key. The only Claude call in the app.
    private var pendingNotes: Bool {
        progress == nil && pendingDetails.isEmpty && model.claude != nil && engine.needsNotes
    }

    private func compareNotes() async {
        guard let claude = model.claude else { return }
        var questions: [NarrowingEngine.NoteQuestion] = []
        do {
            questions = try await claude.noteQuestions(engine.candidates)
        } catch {
            guard !Task.isCancelled else { return }
            self.error = "Couldn\u{2019}t compare the notes: \(error.localizedDescription)"
        }
        guard !Task.isCancelled else { return }
        // Recorded even when Claude failed or found nothing, so it isn't asked again.
        withAnimation(handoff) { engine.addNotes(questions) }
    }
}
