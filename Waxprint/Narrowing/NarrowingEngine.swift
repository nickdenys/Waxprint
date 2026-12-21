import Foundation

/// Owns the candidate list (ADR 3). Plain Swift with no network: it works out
/// which question splits the candidates best, removes the ones an answer rules
/// out, and records every step as evidence.
nonisolated struct NarrowingEngine: Sendable {
    struct Question: Hashable, Sendable {
        let detail: Detail
        /// Answer buttons, in display order.
        let options: [String]
    }

    /// A yes/no question Claude found in Discogs' notes, with each release's
    /// answer where the notes say it (ADR 3: the engine still decides).
    struct NoteQuestion: Hashable, Sendable, Codable {
        /// Short, for the evidence list: "Cat# on inner sleeve".
        let name: String
        let question: String
        /// Releases whose notes say the answer is yes, and no. Releases in
        /// neither, or in both, survive either answer.
        let yes: Set<Int>
        let no: Set<Int>
    }

    struct Step: Hashable, Sendable {
        let detail: Detail
        let answer: String
        let removed: [Int]
    }

    private(set) var candidates: [Candidate]
    private(set) var steps: [Step] = []
    /// Details already asked, answered or skipped; never asked twice.
    private var asked: Set<Detail> = []
    /// Questions since one last removed a candidate, skips included.
    private var fruitlessInARow = 0
    /// After this many questions in a row remove nobody, what's left to ask
    /// can't be checked on the record, so the engine stops and shows the
    /// comparison instead.
    static let maxFruitlessInARow = 3
    /// Full details (runouts, plants, colors) load only for this many or fewer (ADR 4).
    static let detailLimit = 30

    /// The next question, worked out once per change rather than on every
    /// screen refresh: with 600 versions, building the table takes a while.
    private var cachedQuestion: Question?
    /// How many releases each answer to the cached question keeps.
    private var cachedKeeps: [String: Int] = [:]
    /// The state before each answer, skip, or reading, newest last.
    private var previous: [NarrowingEngine] = []
    /// Every release detail loaded so far, so going back keeps them.
    private var loaded: [Int: Release] = [:]
    /// Every question Claude found in the notes, kept when going back too.
    private var notes: [NoteQuestion] = []
    /// The releases Claude has compared, once per stuck set.
    private var notesCompared: [Set<Int>] = []

    init(candidates: [Candidate]) {
        self.candidates = candidates
        refresh()
    }

    /// One candidate left: the match.
    var match: Candidate? { candidates.count == 1 ? candidates[0] : nil }

    /// Stop when one is left, or when nothing left to ask tells the rest apart.
    var isFinished: Bool { match != nil || nextQuestion() == nil }

    /// The question whose worst answer leaves the fewest candidates. Questions
    /// where no answer removes anyone are never asked.
    func nextQuestion() -> Question? { cachedQuestion }

    /// How many releases each option of `nextQuestion()` would keep, such as
    /// "Black" → 12, for the answer tiles. Read-only: the same counts the
    /// engine picks the question by, and answering still removes exactly the
    /// releases that can't give the answer (ADR 3). Empty for a runout reading.
    var keeps: [String: Int] { cachedKeeps }

    private mutating func refresh() {
        (cachedQuestion, cachedKeeps) = bestQuestion()
    }

    private func bestQuestion() -> (Question?, [String: Int]) {
        guard candidates.count > 1, fruitlessInARow < Self.maxFruitlessInARow else { return (nil, [:]) }
        let table = self.table
        var best: (question: Question, worst: Int, total: Int, keeps: [String: Int])?

        for (detail, answers) in table where !asked.contains(detail) {
            let options = detail.isYesNo
                ? [Detail.yes, Detail.no]
                : answers.values.reduce(into: Set<String>()) { $0.formUnion($1) }.sorted()
            guard options.count > 1 else { continue }

            let survivors = options.map { option in
                candidates.count { answers[$0.id]?.contains(option) ?? true }
            }
            guard survivors.contains(where: { $0 < candidates.count }) else { continue }
            let worst = survivors.max()!
            let total = survivors.reduce(0, +)

            let question = Question(detail: detail, options: options)
            if let b = best {
                let better = (worst, total, detail.kind, options.count, detail.value ?? "")
                    < (b.worst, b.total, b.question.detail.kind, b.question.options.count, b.question.detail.value ?? "")
                if !better { continue }
            }
            best = (question, worst, total, Dictionary(uniqueKeysWithValues: zip(options, survivors)))
        }

        // Reading a whole runout can split many releases at once, but it's more
        // work than a tap, so it's asked only when it beats every other question.
        // Its worst case counts the releases with a runout within one edit of
        // the one read, since the matcher keeps those too (ADR 5).
        let runouts = candidates.map { $0.release.map(RunoutMatcher.runouts) ?? [:] }
        let sides = Set(runouts.flatMap(\.keys))
        for side in sides.sorted(by: { ($0 ?? "") < ($1 ?? "") }) {
            let detail = Detail(kind: .runoutReading, side: side)
            guard !asked.contains(detail) else { continue }
            let variants = runouts.map { Set($0[side] ?? []) }
            let readings = variants.reduce(into: Set<String>()) { $0.formUnion($1) }
            let worst = readings.map { reading in
                variants.count { $0.isEmpty || $0.contains { Self.withinOneEdit($0, reading) } }
            }.max() ?? candidates.count
            if worst < best?.worst ?? candidates.count {
                best = (Question(detail: detail, options: []), worst, 0, [:])
            }
        }
        return (best?.question, best?.keeps ?? [:])
    }

    /// The answers each candidate could give, for every detail: Discogs' data,
    /// plus Claude's note questions.
    private var table: DetailTable.Table {
        var table = DetailTable.build(candidates)
        let ids = Set(candidates.map(\.id))
        for note in notes {
            let detail = Detail(kind: .note, value: note.name, asking: note.question)
            for id in note.yes.symmetricDifference(note.no) where ids.contains(id) {
                table[detail, default: [:]][id] = [note.yes.contains(id) ? Detail.yes : Detail.no]
            }
        }
        return table
    }

    /// What each candidate could answer to `detail`; a candidate left out survives any answer.
    func answers(to detail: Detail) -> [Int: Set<String>] { table[detail] ?? [:] }

    /// Nothing left to ask would end on Can't tell apart, so Claude should
    /// compare the notes: the only Claude call in the app, made as late as
    /// possible to keep costs down. Once per set of releases; a smaller set
    /// stuck later was already in what Claude saw.
    var needsNotes: Bool {
        guard match == nil, nextQuestion() == nil, !needsDetails,
              candidates.count <= Self.stuckDetailLimit,
              candidates.contains(where: { !($0.release?.notes ?? "").isEmpty }) else { return false }
        let ids = Set(candidates.map(\.id))
        return !notesCompared.contains { $0.isSuperset(of: ids) }
    }

    /// Adds questions Claude found comparing the notes of the releases left,
    /// or none when it found nothing; either way they aren't compared again.
    /// The engine asks them only where they split the releases left, like
    /// any other question.
    mutating func addNotes(_ questions: [NoteQuestion]) {
        notesCompared.append(Set(candidates.map(\.id)))
        notes += questions
        if !questions.isEmpty { fruitlessInARow = 0 }
        refresh()
    }

    /// At most one inserted, deleted, or changed character apart.
    static func withinOneEdit(_ a: String, _ b: String) -> Bool {
        let a = Array(a.utf8), b = Array(b.utf8)
        guard abs(a.count - b.count) <= 1 else { return false }
        var i = 0, j = 0, edits = 0
        while i < a.count, j < b.count {
            if a[i] == b[j] { i += 1; j += 1; continue }
            edits += 1
            if edits > 1 { return false }
            if a.count > b.count { i += 1 } else if b.count > a.count { j += 1 } else { i += 1; j += 1 }
        }
        return edits + (a.count - i) + (b.count - j) <= 1
    }

    /// Removes the candidates that can't give `answer`. A candidate with no data
    /// for this detail stays.
    mutating func answer(_ question: Question, with answer: String) {
        remember()
        let answers = self.answers(to: question.detail)
        let removed = candidates.filter { !(answers[$0.id]?.contains(answer) ?? true) }.map(\.id)
        candidates.removeAll { removed.contains($0.id) }
        asked.insert(question.detail)
        fruitlessInARow = removed.isEmpty ? fruitlessInARow + 1 : 0
        steps.append(Step(detail: question.detail, answer: answer, removed: removed))
        refresh()
    }

    /// Nick read a runout on `side`. Keeps the candidates it fits (ADR 5);
    /// returns false and removes no one when it fits nothing clearly. A reading
    /// given in reply to `question` counts as its answer, so it isn't asked again.
    mutating func read(_ transcript: String, side: String?, answering question: Question? = nil) -> Bool {
        guard let fits = RunoutMatcher.match(transcript, side: side, candidates: candidates) else { return false }
        remember()
        if let question { asked.insert(question.detail) }
        asked.insert(Detail(kind: .runoutReading, side: side))
        let removed = candidates.filter { !fits.contains($0.id) }.map(\.id)
        candidates.removeAll { removed.contains($0.id) }
        fruitlessInARow = removed.isEmpty ? fruitlessInARow + 1 : 0
        steps.append(Step(detail: Detail(kind: .runoutReading, side: side), answer: transcript, removed: removed))
        refresh()
        return true
    }

    /// "I can't tell": never ask this detail again.
    mutating func skip(_ question: Question) {
        remember()
        asked.insert(question.detail)
        fruitlessInARow += 1
        refresh()
    }

    var canGoBack: Bool { !previous.isEmpty }

    /// Undoes the last answer, skip, or reading. Release details loaded since
    /// stay, which can change the question asked next.
    mutating func goBack() {
        guard var last = previous.popLast() else { return }
        last.previous = previous
        last.loaded = loaded
        var gained = last.notes != notes
        last.notes = notes
        last.notesCompared = notesCompared
        for i in last.candidates.indices where last.candidates[i].release == nil {
            guard let release = loaded[last.candidates[i].id] else { continue }
            last.candidates[i].release = release
            gained = true
        }
        if gained {
            last.fruitlessInARow = 0
            last.refresh()
        }
        self = last
    }

    private mutating func remember() {
        var state = self
        state.previous = []
        state.loaded = [:]
        state.notes = []
        state.notesCompared = []
        previous.append(state)
    }

    /// Swaps in loaded details for candidates that only had search data. The
    /// details bring new questions, so earlier fruitless ones no longer count.
    mutating func attach(_ releases: [Release]) {
        let byID = Dictionary(releases.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        loaded.merge(byID) { _, new in new }
        for i in candidates.indices {
            if let release = byID[candidates[i].id] { candidates[i].release = release }
        }
        if !releases.isEmpty { fruitlessInARow = 0 }
        refresh()
    }

    /// When search data has nothing left to ask, details load for up to this
    /// many, since only runouts and credits can tell them apart: about one
    /// minute of requests (ADR 4).
    static let stuckDetailLimit = 50

    /// Few enough left to load their full details, and some still lack them.
    var needsDetails: Bool {
        guard candidates.contains(where: { $0.release == nil }) else { return false }
        return candidates.count <= Self.detailLimit
            || (candidates.count <= Self.stuckDetailLimit && nextQuestion() == nil)
    }
}
