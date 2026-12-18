import Foundation

/// Matches a runout Nick read out loud (or typed) against the runouts the
/// remaining candidates can have (ADR 5). Picking the closest of a few known
/// codes works even from a garbled transcript.
nonisolated enum RunoutMatcher {
    /// A match must be at most this far off, as edits per character read.
    static let maxScore = 0.3
    /// Candidates within this many edits per character read of the best are
    /// kept as well, and always those within one edit, so a single misheard
    /// character never removes a release.
    static let margin = 0.1

    /// The candidates whose runout on `side` fits `transcript`, plus every
    /// candidate that lists no runout for that side. Nil when the transcript is
    /// too short or fits nothing well enough: then the engine removes no one.
    static func match(_ transcript: String, side: String?, candidates: [Candidate]) -> Set<Int>? {
        let read = normalize(transcript)
        guard read.count >= 4 else { return nil }

        var edits: [Int: Int] = [:]
        var unknown: Set<Int> = []
        for candidate in candidates {
            let variants = candidate.release.flatMap { runouts($0)[side] } ?? []
            if variants.isEmpty { unknown.insert(candidate.id); continue }
            // A runout is a circle, and Discogs starts it wherever the
            // contributor did; written twice, every starting point is in there.
            edits[candidate.id] = variants.map { distance(read, within: $0 + $0) }.min()
        }
        guard let best = edits.values.min(), Double(best) / Double(read.count) <= maxScore else { return nil }
        let slack = max(1, Int((margin * Double(read.count)).rounded(.up)))
        return Set(edits.filter { $0.value <= best + slack }.keys).union(unknown)
    }

    /// Normalized runout variants per side, labels left out.
    static func runouts(_ release: Release) -> [String?: [String]] {
        var sides: [String?: [String]] = [:]
        for id in release.identifiers ?? [] where id.type == "Matrix / Runout" {
            let description = (id.description ?? "").lowercased()
            if description.contains("label") { continue }
            let value = normalize(id.value.replacing(#/\[[^\]]*\]|\([^)]*\)/#, with: ""))
            if !value.isEmpty { sides[DetailTable.side(in: description), default: []].append(value) }
        }
        return sides
    }

    /// Words worth priming speech recognition with: the letter words in the
    /// candidates' runouts on `side`, such as "UTOPIA" and "MPO", most
    /// common first, within Apple's limit of 100.
    static func vocabulary(side: String?, candidates: [Candidate]) -> [String] {
        var counts: [String: Int] = [:]
        for release in candidates.compactMap(\.release) {
            for variant in DetailTable.runoutsBySide(release)[side] ?? [] {
                for word in variant where word.contains(where: \.isLetter) { counts[word, default: 0] += 1 }
            }
        }
        return counts.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(100).map(\.key)
    }

    /// Uppercase letters and digits only. Spoken number words become digits
    /// ("four" → 4), letter names become letters ("bee" → B, "alpha" → A), and
    /// "half" and "½" both become HALF.
    static func normalize(_ text: String) -> String {
        let spaced = text.lowercased()
            .replacingOccurrences(of: "½", with: " half ")
            .replacingOccurrences(of: "1/2", with: " half ")
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "\u{2019}", with: "")
        let words = spaced.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        var out = ""
        var repeatNext = false
        var i = 0
        while i < words.count {
            let w = words[i]
            i += 1
            if w == "double" { repeatNext = true; continue }
            var piece: String
            if let tens = tens[w] {
                // "twenty one" is 21, not 201.
                if i < words.count, let unit = numbers[words[i]], unit.count == 1, unit != "0" {
                    piece = String(tens) + unit
                    i += 1
                } else {
                    piece = String(tens) + "0"
                }
            } else if let digit = numbers[w] {
                piece = digit
            } else if let letter = letters[w] {
                piece = letter
            } else if fillers.contains(w) {
                continue
            } else {
                piece = w.uppercased()
            }
            if repeatNext { piece += piece; repeatNext = false }
            out += piece
        }
        return out.filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }

    /// Fewest edits to turn `read` into some stretch of `runout`, so Nick can
    /// read just part of a long runout.
    static func distance(_ read: String, within runout: String) -> Int {
        let a = Array(read), b = Array(runout)
        guard !a.isEmpty else { return 0 }
        var previous = Array(repeating: 0, count: b.count + 1)
        for i in 1...a.count {
            var current = [i] + Array(repeating: 0, count: b.count)
            for j in 1...max(b.count, 1) where j <= b.count {
                current[j] = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
            }
            previous = current
        }
        return previous.min() ?? a.count
    }

    private static let numbers: [String: String] = [
        "zero": "0", "oh": "0", "one": "1", "two": "2", "three": "3", "four": "4", "five": "5",
        "six": "6", "seven": "7", "eight": "8", "nine": "9", "ten": "10", "eleven": "11", "twelve": "12",
        "thirteen": "13", "fourteen": "14", "fifteen": "15", "sixteen": "16", "seventeen": "17",
        "eighteen": "18", "nineteen": "19",
    ]

    private static let tens: [String: Int] = [
        "twenty": 2, "thirty": 3, "forty": 4, "fifty": 5, "sixty": 6, "seventy": 7, "eighty": 8, "ninety": 9,
    ]

    private static let letters: [String: String] = [
        "bee": "B", "see": "C", "sea": "C", "dee": "D", "eff": "F", "gee": "G", "aitch": "H", "jay": "J",
        "kay": "K", "el": "L", "em": "M", "en": "N", "pee": "P", "cue": "Q", "queue": "Q", "are": "R",
        "ess": "S", "tee": "T", "you": "U", "vee": "V", "ex": "X", "why": "Y", "zed": "Z", "zee": "Z",
        "alpha": "A", "bravo": "B", "charlie": "C", "delta": "D", "echo": "E", "foxtrot": "F", "golf": "G",
        "hotel": "H", "india": "I", "juliet": "J", "kilo": "K", "lima": "L", "mike": "M", "november": "N",
        "oscar": "O", "papa": "P", "quebec": "Q", "romeo": "R", "sierra": "S", "tango": "T", "uniform": "U",
        "victor": "V", "whiskey": "W", "xray": "X", "yankee": "Y", "zulu": "Z",
    ]

    /// Words people say around a runout that aren't part of it.
    private static let fillers: Set<String> = [
        "dash", "hyphen", "slash", "space", "dot", "then", "and", "uh", "um",
        "it", "its", "says", "reads", "runout", "theres", "the",
    ]
}
