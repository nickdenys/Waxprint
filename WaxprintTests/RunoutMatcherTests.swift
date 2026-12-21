import Foundation
import Testing
@testable import Waxprint

struct RunoutMatcherTests {
    /// How dictation might write a runout read letter by letter: digits as
    /// words, single letters as their names, words as words.
    static func spoken(_ runout: String) -> String {
        let digits = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine"]
        let names: [Character: String] = ["B": "bee", "C": "see", "D": "dee", "P": "pee", "T": "tee", "V": "vee", "X": "ex"]
        return runout.split(whereSeparator: \.isWhitespace).map { word in
            if word.count == 1, let c = word.first, let name = names[c] { return name }
            if word.allSatisfy({ $0.isASCII && $0.isNumber }) { return word.map { digits[Int(String($0))!] }.joined(separator: " ") }
            return word.lowercased()
        }.joined(separator: " ")
    }

    /// Drops every seventh letter or digit, like a misheard reading.
    static func garbled(_ text: String) -> String {
        var count = 0
        return String(text.filter { c in
            guard c.isLetter || c.isNumber else { return true }
            count += 1
            return count % 7 != 0
        })
    }

    /// Starts reading at the middle word, as when Nick begins somewhere else
    /// on the circle than the Discogs contributor did.
    static func rotated(_ text: String) -> String {
        let words = text.split(whereSeparator: \.isWhitespace)
        let half = words.count / 2
        return (words[half...] + words[..<half]).joined(separator: " ")
    }

    /// Readings that differ from the release's own Discogs text: started
    /// elsewhere on the circle, or with characters misheard.
    @Test func readingsAlwaysKeepTheTrueReleaseAndOftenNarrow() throws {
        let records: [NarrowingEngineTests.Record] = try NarrowingEngineTests.load("barcoded.json")
        var readings = 0, narrowed = 0
        for record in records {
            let candidates = try NarrowingEngineTests.candidates(for: record.barcode)
            guard candidates.count > 1 else { continue }
            let truth = try #require(candidates.first { $0.id == record.release }?.release)
            for id in truth.identifiers ?? [] where id.type == "Matrix / Runout" && !(id.description ?? "").lowercased().contains("label") {
                let side = DetailTable.side(in: (id.description ?? "").lowercased())
                let spoken = Self.spoken(id.value)
                for transcript in [Self.rotated(spoken), Self.garbled(spoken), Self.garbled(Self.rotated(spoken))] {
                    var engine = NarrowingEngine(candidates: candidates)
                    guard engine.read(transcript, side: side) else { continue }
                    readings += 1
                    #expect(engine.candidates.contains { $0.id == record.release }, "\(record.release) lost on \(transcript)")
                    if engine.candidates.count < candidates.count { narrowed += 1 }
                }
            }
        }
        #expect(readings > 100)
        #expect(narrowed > readings / 3)
    }

    @Test func readingFromAnotherStartKeepsTheTrueRelease() throws {
        // Discogs lists 22397635's side A starting at "MILES ABBEY ROAD"; its
        // siblings start at the catalog number, as Nick might.
        var engine = NarrowingEngine(candidates: try NarrowingEngineTests.candidates(for: "0602567098348"))
        let matched = engine.read("0602557455397 A 21 245542 A MILES ABBEY ROAD RM30 HALF SPEED MPO", side: "A")
        #expect(matched)
        #expect(engine.candidates.contains { $0.id == 22397635 })
    }

    @Test func picksTheCloseRunoutAndRemovesTheOther() {
        func candidate(_ id: Int, _ runoutA: String) -> Candidate {
            let release = Release(id: id, title: "X", country: nil, year: nil, labels: nil, formats: nil,
                                  identifiers: [.init(type: "Matrix / Runout", value: runoutA, description: "Runout side A")], companies: nil)
            return Candidate(summary: SearchResult(id: id, title: "X", country: nil, year: nil, label: nil, catno: nil, format: nil, thumb: nil), release: release)
        }
        let candidates = [candidate(1, "PB 41447 A2 UTOPIA MS"), candidate(2, "PB 41447 A4 UTOPIA"), candidate(3, "YEX 773-1")]
        #expect(RunoutMatcher.match("pee bee four one four four seven a two utopia em ess", side: "A", candidates: candidates) == [1])
        // One misheard character in a short reading removes no one.
        let short = [candidate(1, "B0027772-01 A1"), candidate(2, "B0027772-01 A2")]
        #expect(RunoutMatcher.match("seven seven two oh one a two", side: "A", candidates: short) == [1, 2])
        // Too far from everything: no one is removed.
        #expect(RunoutMatcher.match("hello there friend", side: "A", candidates: candidates) == nil)
        // A runout for another side says nothing about side A candidates.
        #expect(RunoutMatcher.match("pee bee four one four four seven", side: "B", candidates: candidates) == nil)
    }

    @Test func normalizesSpokenForms() {
        #expect(RunoutMatcher.normalize("Miles, Abbey Road ½ speed") == RunoutMatcher.normalize("miles abbey road half speed"))
        #expect(RunoutMatcher.normalize("bee gee two four two two two dash oh one") == "BG24222-01".filter { $0 != "-" })
        #expect(RunoutMatcher.normalize("it says twenty one double four seventy") == "214470")
        #expect(RunoutMatcher.normalize("there's MPO, it's twenty") == "MPO20")
    }
}

struct SpokenAnswerTests {
    @Test func yesNoAndCantTell() {
        let yesNo = [Detail.yes, Detail.no]
        #expect(SpokenAnswer.parse("Yeah, it does", options: yesNo) == .option(Detail.yes))
        #expect(SpokenAnswer.parse("No it doesn't", options: yesNo) == .option(Detail.no))
        #expect(SpokenAnswer.parse("I'm not sure", options: yesNo) == .cantTell)
        #expect(SpokenAnswer.parse("I can’t tell", options: yesNo) == .cantTell)
        #expect(SpokenAnswer.parse("purple", options: yesNo) == nil)
        // Both said: unclear, so no answer rather than a wrong one.
        #expect(SpokenAnswer.parse("Yes… no, sorry, no", options: yesNo) == nil)
        #expect(SpokenAnswer.parse("That's not correct", options: yesNo) == .option(Detail.no))
    }

    @Test func choicesPreferTheLongestNamedOption() {
        let countries = ["Europe", "US", "USA & Europe"]
        #expect(SpokenAnswer.parse("It says made in the United States", options: countries) == .option("US"))
        #expect(SpokenAnswer.parse("Europe", options: countries) == .option("Europe"))
        #expect(SpokenAnswer.parse("USA and Europe", options: countries) == .option("USA & Europe"))
        #expect(SpokenAnswer.parse("Russia", options: countries) == nil)
        #expect(SpokenAnswer.parse("Let me tell us… it's UK", options: ["UK", "US"]) == nil)
    }

    @Test func partialWordsAnswerOnlyWhenNothingMoreCanChangeIt() {
        let countries = ["Netherlands", "UK", "US", "USA & Europe"]
        #expect(SpokenAnswer.parse("United", options: countries, partial: true) == nil)
        #expect(SpokenAnswer.parse("United Kingdom", options: countries, partial: true) == .option("UK"))
        // "USA" may still become "USA and Europe".
        #expect(SpokenAnswer.parse("USA", options: countries, partial: true) == nil)
        #expect(SpokenAnswer.parse("USA", options: countries) == .option("US"))
        #expect(SpokenAnswer.parse("USA and Europe", options: countries, partial: true) == .option("USA & Europe"))
        let yesNo = [Detail.yes, Detail.no]
        // "I'm not" may still become "I'm not sure".
        #expect(SpokenAnswer.parse("I'm not", options: yesNo, partial: true) == nil)
        #expect(SpokenAnswer.parse("I'm not sure", options: yesNo, partial: true) == .cantTell)
        #expect(SpokenAnswer.parse("No", options: yesNo, partial: true) == .option(Detail.no))
    }

    @Test func decadesBySpokenName() {
        let decades = ["1960s", "1970s", "2010s"]
        #expect(SpokenAnswer.parse("the seventies", options: decades) == .option("1970s"))
        #expect(SpokenAnswer.parse("Late ’60s I think", options: decades) == .option("1960s"))
        #expect(SpokenAnswer.parse("1970's", options: decades) == .option("1970s"))
        #expect(SpokenAnswer.parse("twenty tens", options: decades) == .option("2010s"))
        #expect(SpokenAnswer.parse("the eighties", options: decades) == nil)
    }

    @Test func spokenCatalogNumbers() {
        #expect(SpokenAnswer.catalogNumber("P M C one two three oh") == "PMC 1230")
        #expect(SpokenAnswer.catalogNumber("S M A L dash two eight three five") == "SMAL 2835")
        #expect(SpokenAnswer.catalogNumber("SRM 1 1079") == "SRM 11079")
    }
}

struct ConditionGradeTests {
    static let media = ["Mint (M)", "Near Mint (NM or M-)", "Very Good Plus (VG+)", "Very Good (VG)", "Good Plus (G+)", "Good (G)", "Fair (F)", "Poor (P)"]

    @Test func spokenGradesPickTheLongestName() {
        #expect(SpokenAnswer.grade("very good plus", options: Self.media) == "Very Good Plus (VG+)")
        #expect(SpokenAnswer.grade("V G plus", options: Self.media) == "Very Good Plus (VG+)")
        #expect(SpokenAnswer.grade("VG+", options: Self.media) == "Very Good Plus (VG+)")
        #expect(SpokenAnswer.grade("it's near mint", options: Self.media) == "Near Mint (NM or M-)")
        #expect(SpokenAnswer.grade("M minus", options: Self.media) == "Near Mint (NM or M-)")
        #expect(SpokenAnswer.grade("Mint", options: Self.media) == "Mint (M)")
        #expect(SpokenAnswer.grade("good", options: Self.media) == "Good (G)")
        #expect(SpokenAnswer.grade("generic", options: ["Generic", "No Cover"] + Self.media) == "Generic")
        #expect(SpokenAnswer.grade("purple", options: Self.media) == nil)
        #expect(SpokenAnswer.grade("mint minus", options: Self.media) == "Near Mint (NM or M-)")
        #expect(SpokenAnswer.grade("M-", options: Self.media) == "Near Mint (NM or M-)")
        #expect(SpokenAnswer.grade("near-mint", options: Self.media) == "Near Mint (NM or M-)")
        #expect(SpokenAnswer.grade("G plus", options: Self.media) == "Good Plus (G+)")
        // Two grades named: no answer rather than a guess.
        #expect(SpokenAnswer.grade("VG, sleeve G plus", options: Self.media) == nil)
        #expect(SpokenAnswer.grade("not VG plus, just VG", options: Self.media) == nil)
    }
}
