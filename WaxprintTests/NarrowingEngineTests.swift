import Foundation
import Testing
@testable import Waxprint

/// Runs the engine on the saved Discogs data for the 10 barcoded test records
/// (scripts/fetch-testdata.sh), answering every question the way Nick's own copy would.
struct NarrowingEngineTests {
    static let data = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "TestData")

    /// Wish You Were Here (2016): 9180570 matches it on every structured field;
    /// only the notes differ (catalog number printed on the inner sleeve).
    static let needsNotes: Set<Int> = [25885156]

    struct Record: Decodable { let release: Int; let barcode: String }

    static func load<T: Decodable>(_ path: String) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(contentsOf: data.appending(path: path)))
    }

    static func candidates(for barcode: String) throws -> [Candidate] {
        let page: SearchPage = try load("search/\(barcode).json")
        return try page.results.map { Candidate(summary: $0, release: try load("releases/\($0.id).json")) }
    }

    /// Nick's answer: his release's single answer, or nil ("I can't tell") when
    /// Discogs lists several or none for it.
    static func answer(_ question: NarrowingEngine.Question, truth: Candidate, in engine: NarrowingEngine) -> String? {
        let answers = DetailTable.build(engine.candidates)[question.detail]?[truth.id]
        guard let answers, answers.count == 1 else { return nil }
        return answers.first
    }

    struct Outcome { let correct: Bool; let wrongSingle: Bool; let questions: Int; let left: Int }

    static func run(_ record: Record) throws -> Outcome {
        let candidates = try candidates(for: record.barcode)
        let truth = try #require(candidates.first { $0.id == record.release })
        var engine = NarrowingEngine(candidates: candidates)
        var asked = 0
        while let question = engine.nextQuestion(), asked < 20 {
            asked += 1
            if let answer = answer(question, truth: truth, in: engine) {
                engine.answer(question, with: answer)
            } else {
                engine.skip(question)
            }
        }
        let questions = asked
        if let match = engine.match {
            return Outcome(correct: match.id == record.release, wrongSingle: match.id != record.release, questions: questions, left: 1)
        }
        // Several left: never wrong, but only correct if Nick's release is still there.
        return Outcome(correct: false, wrongSingle: false, questions: questions, left: engine.candidates.count)
    }

    @Test func barcodedRecordsNarrowToTheRightRelease() throws {
        let records: [Record] = try Self.load("barcoded.json")
        #expect(records.count == 10)
        var correct = 0, asked = 0
        for record in records {
            let outcome = try Self.run(record)
            if Self.needsNotes.contains(record.release) {
                withKnownIssue("Only Discogs' notes tell it apart from its twin release") {
                    #expect(outcome.correct)
                }
            } else {
                #expect(outcome.correct, "release \(record.release) ended with \(outcome.left) left after \(outcome.questions) questions")
            }
            #expect(!outcome.wrongSingle, "release \(record.release) ended on the wrong release")
            if outcome.correct { correct += 1 }
            asked += outcome.questions
        }
        // Slice 2 is done when all 10 end on the right release with 5 questions or fewer on average.
        #expect(correct == 10 - Self.needsNotes.count)
        #expect(Double(asked) / 10 <= 5)
    }

    @Test func neverRemovesTheTrueReleaseForAnyRecord() throws {
        let records: [Record] = try Self.load("barcoded.json")
        for record in records {
            let candidates = try Self.candidates(for: record.barcode)
            let truth = try #require(candidates.first { $0.id == record.release })
            var engine = NarrowingEngine(candidates: candidates)
            while let question = engine.nextQuestion() {
                if let answer = Self.answer(question, truth: truth, in: engine) {
                    engine.answer(question, with: answer)
                } else {
                    engine.skip(question)
                }
                #expect(engine.candidates.contains { $0.id == record.release })
            }
        }
    }

    @Test func unknownCandidatesSurviveAnswers() {
        func result(_ id: Int, country: String?) -> Candidate {
            Candidate(summary: SearchResult(id: id, title: "X", country: country, year: nil, label: nil, catno: nil, format: nil, thumb: nil))
        }
        var engine = NarrowingEngine(candidates: [result(1, country: "US"), result(2, country: "UK"), result(3, country: nil)])
        let question = try! #require(engine.nextQuestion())
        #expect(question.detail.kind == .country)
        engine.answer(question, with: "UK")
        #expect(Set(engine.candidates.map(\.id)) == [2, 3])
        #expect(engine.steps.last?.removed == [1])
    }

    @Test func regionsSurviveEveryCountryTheyCover() {
        func result(_ id: Int, _ country: String) -> Candidate {
            Candidate(summary: SearchResult(id: id, title: "X", country: country, year: nil, label: nil, catno: nil, format: nil, thumb: nil))
        }
        var engine = NarrowingEngine(candidates: [result(1, "US"), result(2, "USA & Europe"), result(3, "Worldwide"), result(4, "Japan")])
        let question = try! #require(engine.nextQuestion())
        #expect(question.options == ["Europe", "Japan", "US"])
        engine.answer(question, with: "Europe")
        #expect(Set(engine.candidates.map(\.id)) == [2, 3])
    }

    @Test func normalizesSpellingVariants() {
        #expect(DetailTable.normalize("½-Speed Mastered") == DetailTable.normalize("1/2 Speed Master"))
        #expect(DetailTable.normalize("180g") == DetailTable.normalize("180 Gram"))
        #expect(DetailTable.normalize("Red") != DetailTable.normalize("Red Transparent"))
    }
}
