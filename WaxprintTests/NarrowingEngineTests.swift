import AVFoundation
import CryptoKit
import Foundation
import Synchronization
import Testing
@testable import Waxprint

/// Runs the engine on the saved Discogs data for the 10 barcoded test records
/// (scripts/fetch-testdata.sh), answering every question the way Nick's own copy would.
struct NarrowingEngineTests {
    static let data = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "TestData")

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
        let answers = engine.answers(to: question.detail)[truth.id]
        guard let answers, answers.count == 1 else { return nil }
        return answers.first
    }

    struct Outcome {
        let correct: Bool
        let wrongSingle: Bool
        /// Nick's release is still among those left.
        let kept: Bool
        let questions: Int
        let left: Int
    }

    static func run(_ record: Record) throws -> Outcome {
        narrow(try candidates(for: record.barcode), truth: record.release)
    }

    /// Release IDs the saved data lacks details for; add them to
    /// TestData/details-needed.txt and rerun scripts/fetch-testdata.sh.
    static let missingDetails = Mutex<Set<Int>>([])

    /// Saved full details, or nil when they haven't been downloaded.
    static func details(_ id: Int) -> Release? {
        guard let release: Release = try? load("releases/\(id).json") else {
            missingDetails.withLock { _ = $0.insert(id) }
            return nil
        }
        return release
    }

    /// Request hashes with no recorded reply; run scripts/record-claude.sh.
    static let missingReplies = Mutex<Set<String>>([])

    /// Claude's recorded reply comparing these releases' notes, keyed by a
    /// hash of the request, so changing the prompt asks for a new recording.
    /// A missing reply's request goes to TestData/claude/requests.
    static func recordedNotes(_ candidates: [Candidate]) -> [NarrowingEngine.NoteQuestion] {
        let body = ClaudeClient.notesRequest(candidates)
        let key = SHA256.hash(data: body).prefix(8).map { String(format: "%02x", $0) }.joined()
        let folder = data.appending(path: "claude")
        guard let reply = try? Data(contentsOf: folder.appending(path: "\(key).json")) else {
            try? FileManager.default.createDirectory(at: folder.appending(path: "requests"), withIntermediateDirectories: true)
            try? body.write(to: folder.appending(path: "requests/\(key).json"))
            missingReplies.withLock { _ = $0.insert(key) }
            return []
        }
        return (try? ClaudeClient.noteQuestions(from: reply, candidates: candidates)) ?? []
    }

    /// Asks and answers as Nick's copy would, loading full details once few
    /// enough are left and asking Claude about the notes when stuck, as the
    /// app does.
    static func narrow(_ start: [Candidate], truth: Int) -> Outcome {
        var engine = NarrowingEngine(candidates: start)
        var asked = 0
        while asked < 20 {
            if engine.needsDetails {
                engine.attach(engine.candidates.filter { $0.release == nil }.compactMap { details($0.id) })
            }
            guard let question = engine.nextQuestion() else {
                if engine.needsNotes {
                    engine.addNotes(recordedNotes(engine.candidates))
                    continue
                }
                break
            }
            asked += 1
            let current = engine.candidates.first { $0.id == truth }
            if question.detail.kind == .runoutReading {
                // Nick reads his side's runout, with a few characters misheard.
                let reading = current?.release.flatMap { runout(of: $0, side: question.detail.side) }
                if let reading, engine.read(RunoutMatcherTests.garbled(RunoutMatcherTests.spoken(reading)), side: question.detail.side, answering: question) { continue }
                engine.skip(question)
            } else if let current, let answer = answer(question, truth: current, in: engine) {
                engine.answer(question, with: answer)
            } else {
                engine.skip(question)
            }
        }
        let kept = engine.candidates.contains { $0.id == truth }
        if let match = engine.match {
            return Outcome(correct: kept, wrongSingle: !kept, kept: kept, questions: asked, left: 1)
        }
        // Several left: never wrong, but not a match either.
        return Outcome(correct: false, wrongSingle: false, kept: kept, questions: asked, left: engine.candidates.count)
    }

    /// The first runout Discogs lists for `side` on this release, as written.
    static func runout(of release: Release, side: String?) -> String? {
        release.identifiers?.first { id in
            let description = (id.description ?? "").lowercased()
            return id.type == "Matrix / Runout" && !description.contains("label") && DetailTable.side(in: description) == side
        }?.value
    }

    struct NoBarcodeRecord: Decodable { let release: Int; let master: Int; let catno: String; let catnoFile: String }

    /// Artist and title lead to the master's vinyl versions.
    static func versions(_ record: NoBarcodeRecord) throws -> [Candidate] {
        struct Saved: Decodable { let versions: [MasterVersion] }
        let page: Saved = try load("versions/\(record.master).json")
        return page.versions.map { Candidate(summary: $0.searchResult) }
    }

    /// The catalog number leads to the releases that have exactly it.
    static func catalogNumberResults(_ record: NoBarcodeRecord) throws -> [Candidate] {
        let page: SearchPage = try load("search/\(record.catnoFile).json")
        return DiscogsClient.exactCatalogNumber(record.catno, in: page.results).map { Candidate(summary: $0) }
    }

    @Test(arguments: ["artist and title", "catalog number"])
    func recordsWithoutBarcodeNeverEndOnAWrongRelease(start: String) throws {
        let records: [NoBarcodeRecord] = try Self.load("nobarcode.json")
        #expect(records.count == 10)
        var correct = 0, asked = 0
        for record in records {
            let start = start == "catalog number" ? try Self.catalogNumberResults(record) : try Self.versions(record)
            #expect(start.contains { $0.id == record.release }, "release \(record.release) isn't among the starting candidates")
            let outcome = Self.narrow(start, truth: record.release)
            #expect(!outcome.wrongSingle, "release \(record.release) ended on the wrong release")
            #expect(outcome.kept, "release \(record.release) was removed")
            if outcome.correct { correct += 1 }
            asked += outcome.questions
        }
        let missing = Self.missingDetails.withLock { $0 }
        #expect(missing.isEmpty, "add to TestData/details-needed.txt and rerun scripts/fetch-testdata.sh: \(missing.sorted())")
        let unrecorded = Self.missingReplies.withLock { $0 }
        #expect(unrecorded.isEmpty, "run scripts/record-claude.sh to record Claude's replies: \(unrecorded.sorted())")
        // The other six end side by side with Discogs entries that list a
        // subset of the same runouts, or that differ only in notes (docs/backlog.md).
        #expect(correct >= 4)
        withKnownIssue("Slice 5's target: 9 of 10 right in 5 questions or fewer on average") {
            #expect(correct >= 9)
            #expect(Double(asked) / 10 <= 5)
        }
    }

    @Test func barcodedRecordsNarrowToTheRightRelease() throws {
        let records: [Record] = try Self.load("barcoded.json")
        #expect(records.count == 10)
        var correct = 0, asked = 0
        for record in records {
            let outcome = try Self.run(record)
            // Wish You Were Here (25885156) differs from 9180570 only in its
            // notes, so it relies on the recorded Claude reply.
            #expect(outcome.correct, "release \(record.release) ended with \(outcome.left) left after \(outcome.questions) questions")
            #expect(!outcome.wrongSingle, "release \(record.release) ended on the wrong release")
            if outcome.correct { correct += 1 }
            asked += outcome.questions
        }
        let unrecorded = Self.missingReplies.withLock { $0 }
        #expect(unrecorded.isEmpty, "run scripts/record-claude.sh to record Claude's replies: \(unrecorded.sorted())")
        // Slice 2 is done when all 10 end on the right release with 5 questions or fewer on average.
        #expect(correct == 10)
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

    /// The "keeps 12" on each answer tile is what answering it actually leaves,
    /// at every step of Nick's path, for all 20 records.
    @Test func keepsMatchWhatEachAnswerLeaves() throws {
        let barcoded: [Record] = try Self.load("barcoded.json")
        let noBarcode: [NoBarcodeRecord] = try Self.load("nobarcode.json")
        let starts = try barcoded.map { (try Self.candidates(for: $0.barcode), $0.release) }
            + noBarcode.map { (try Self.versions($0), $0.release) }
        var checked = 0
        for (start, truth) in starts {
            var engine = NarrowingEngine(candidates: start)
            for _ in 0..<20 {
                if engine.needsDetails {
                    engine.attach(engine.candidates.filter { $0.release == nil }.compactMap { Self.details($0.id) })
                }
                guard let question = engine.nextQuestion() else { break }
                if question.detail.kind == .runoutReading {
                    #expect(engine.keeps.isEmpty)
                } else {
                    #expect(Set(engine.keeps.keys) == Set(question.options))
                    for option in question.options {
                        var answered = engine
                        answered.answer(question, with: option)
                        #expect(engine.keeps[option] == answered.candidates.count, "release \(truth), \(question.detail.summary): \(option)")
                        checked += 1
                    }
                }
                let current = engine.candidates.first { $0.id == truth }
                if let current, let answer = Self.answer(question, truth: current, in: engine) {
                    engine.answer(question, with: answer)
                } else {
                    engine.skip(question)
                }
            }
        }
        #expect(checked > 100)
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

    @Test func goingBackUndoesAnswersAndSkipsButKeepsLoadedDetails() throws {
        let records: [Record] = try Self.load("barcoded.json")
        let record = try #require(records.first)
        let full = try Self.candidates(for: record.barcode)
        var engine = NarrowingEngine(candidates: full.map { Candidate(summary: $0.summary) })
        let first = try #require(engine.nextQuestion())
        engine.skip(first)
        let second = try #require(engine.nextQuestion())
        let truth = try #require(full.first { $0.id == record.release })
        engine.answer(second, with: try #require(Self.answer(second, truth: truth, in: engine)))
        engine.attach(engine.candidates.compactMap { c in full.first { $0.id == c.id }?.release })

        engine.goBack()
        #expect(engine.steps.isEmpty)
        #expect(engine.candidates.count == full.count)
        #expect(engine.candidates.contains { $0.release != nil })
        engine.goBack()
        #expect(!engine.canGoBack)
        #expect(engine.nextQuestion() != nil)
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

    @Test func sizesReadAsInchesInQuestions() {
        #expect(Detail(kind: .feature, value: "7\"").question == "Does the sleeve or record show \u{201C}7-inch\u{201D}?")
        #expect(Detail(kind: .feature, value: "12\" 45 RPM").question == "Does the sleeve or record show \u{201C}12-inch 45 RPM\u{201D}?")
        #expect(Detail(kind: .feature, value: "Gatefold").question == "Does the sleeve or record show \u{201C}Gatefold\u{201D}?")
    }

    @Test func spokenQuestionsDropQuotesSoNumbersArentInches() {
        let shown = Detail(kind: .catalogNumber, value: "SES 123").question
        let spoken = Voice.spoken(shown)
        #expect(spoken.text == "Is the catalog number  SES 1 2 3  on the spine, sleeve, or label?")
        #expect(spoken.shownOffset.last == shown.utf16.count)
    }

    @Test func numbersInCodesAreReadDigitByDigitButUnitsStayWhole() {
        let said = { (text: String) in Voice.spoken(text).text }
        // Codes, quoted or not, are spelled out.
        #expect(said("Is it SLS-123 or SES123/45?") == "Is it SLS-1 2 3 or SES1 2 3/4 5?")
        #expect(said("Does either runout include \u{201C}YEX 773-1\u{201D}?") == "Does either runout include  YEX 7 7 3-1 ?")
        // Units, decades, ordinals and years stay whole, in quotes or not.
        #expect(said("Does the sleeve or record show \u{201C}12-inch 45 RPM 180g\u{201D}?") == "Does the sleeve or record show  12-inch 45 RPM 180g ?")
        #expect(said("Was it pressed in the 1970s, on the 20th, in 1975?") == "Was it pressed in the 1970s, on the 20th, in 1975?")
    }

    @Test func longNumbersAreReadDigitByDigit() {
        let shown = "Is it \u{201C}88875184261\u{201D} from 1975, 180g?"
        let spoken = Voice.spoken(shown)
        #expect(spoken.text == "Is it  8 8 8 7 5 1 8 4 2 6 1  from 1975, 180g?")
        // Word highlighting maps the end of each spoken digit onto the shown text:
        // the second "8" ends after two shown digits, the number's end after all 11.
        let second = spoken.text.utf16.count - " 8 7 5 1 8 4 2 6 1  from 1975, 180g?".utf16.count
        #expect(spoken.shownOffset[second] == "Is it \u{201C}88".utf16.count)
        #expect(spoken.shownOffset["Is it  8 8 8 7 5 1 8 4 2 6 1".utf16.count] == "Is it \u{201C}88875184261".utf16.count)
        #expect(spoken.shownOffset.last == shown.utf16.count)
    }

    @Test func misreadWordsGetTheirPronunciation() {
        let text = Voice.spoken(Detail(kind: .feature, value: "180g Live").question).text + " Not the \u{2117} year. Read me the side A runout. A Ltd record."
        let spoken = Voice.pronounced(text)
        var marked: [String] = []
        spoken.enumerateAttribute(NSAttributedString.Key(AVSpeechSynthesisIPANotationAttribute), in: NSRange(location: 0, length: spoken.length)) { value, range, _ in
            if let value = value as? String { marked.append((spoken.string as NSString).substring(with: range) + "=" + value) }
        }
        // The article "A" starting a sentence keeps its own pronunciation.
        #expect(marked == ["record=ˈɹɛkɚd", "g=ɡɹæm", "Live=laɪv", "\u{2117}=pi", "A=eɪ", "Ltd=ˈlɪmɪtɪd", "record=ˈɹɛkɚd"])
        #expect(spoken.string == text)
    }
}
