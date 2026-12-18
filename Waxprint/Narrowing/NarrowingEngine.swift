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

    init(candidates: [Candidate]) {
        self.candidates = candidates
    }

    /// One candidate left: the match.
    var match: Candidate? { candidates.count == 1 ? candidates[0] : nil }

    /// Stop when one is left, or when nothing left to ask tells the rest apart.
    var isFinished: Bool { match != nil || nextQuestion() == nil }

    /// The question whose worst answer leaves the fewest candidates. Questions
    /// where no answer removes anyone are never asked.
    func nextQuestion() -> Question? {
        guard candidates.count > 1, fruitlessInARow < Self.maxFruitlessInARow else { return nil }
        let table = DetailTable.build(candidates)
        var best: (question: Question, worst: Int, total: Int)?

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
            best = (question, worst, total)
        }
        return best?.question
    }

    /// Removes the candidates that can't give `answer`. A candidate with no data
    /// for this detail stays.
    mutating func answer(_ question: Question, with answer: String) {
        let answers = DetailTable.build(candidates)[question.detail] ?? [:]
        let removed = candidates.filter { !(answers[$0.id]?.contains(answer) ?? true) }.map(\.id)
        candidates.removeAll { removed.contains($0.id) }
        asked.insert(question.detail)
        fruitlessInARow = removed.isEmpty ? fruitlessInARow + 1 : 0
        steps.append(Step(detail: question.detail, answer: answer, removed: removed))
    }

    /// Nick read a runout on `side`. Keeps the candidates it fits (ADR 5);
    /// returns false and removes no one when it fits nothing clearly. A reading
    /// given in reply to `question` counts as its answer, so it isn't asked again.
    mutating func read(_ transcript: String, side: String?, answering question: Question? = nil) -> Bool {
        guard let fits = RunoutMatcher.match(transcript, side: side, candidates: candidates) else { return false }
        if let question { asked.insert(question.detail) }
        let removed = candidates.filter { !fits.contains($0.id) }.map(\.id)
        candidates.removeAll { removed.contains($0.id) }
        fruitlessInARow = removed.isEmpty ? fruitlessInARow + 1 : 0
        steps.append(Step(detail: Detail(kind: .runoutReading, side: side), answer: transcript, removed: removed))
        return true
    }

    /// "I can't tell": never ask this detail again.
    mutating func skip(_ question: Question) {
        asked.insert(question.detail)
        fruitlessInARow += 1
    }

    /// Swaps in loaded details for candidates that only had search data.
    mutating func attach(_ releases: [Release]) {
        let byID = Dictionary(releases.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for i in candidates.indices {
            if let release = byID[candidates[i].id] { candidates[i].release = release }
        }
    }
}
