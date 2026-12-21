import Foundation

/// One thing Nick can check on the record, such as its country or whether the
/// side A runout includes "MPO".
nonisolated struct Detail: Hashable, Sendable {
    enum Kind: Int, Comparable, Sendable {
        // Listed in the order the engine prefers when two questions split equally well.
        case country, catalogNumber, label, feature, decade, runout, pressingPlant, sleevePrinter
        /// Nick reads a whole runout, asked for or offered in reply to a runout question.
        case runoutReading
        /// A yes/no question Claude found in Discogs' notes, asked only once
        /// nothing else tells the releases apart.
        case note

        static func < (a: Kind, b: Kind) -> Bool { a.rawValue < b.rawValue }
    }

    let kind: Kind
    /// For yes/no details, what's asked about: a catalog number, a label name,
    /// a format feature, or a runout token. Nil for choice details.
    var value: String?
    /// For runout details, the side ("A", "B", …), or nil when Discogs doesn't say.
    var side: String?
    /// For a note, the question as Claude worded it; `value` is its short name.
    var asking: String?

    static let yes = "Yes"
    static let no = "No"

    var isYesNo: Bool { value != nil }

    /// The question and where to look, spoken together.
    var prompt: String { [question, hint].compactMap { $0 }.joined(separator: " ") }

    /// The question, worded by the app until Claude words it (ADR 3).
    var question: String {
        let v = value ?? ""
        switch kind {
        case .country: return "Where was this pressing made?"
        case .pressingPlant: return "Who pressed it?"
        case .sleevePrinter: return "Who printed the sleeve?"
        case .catalogNumber: return "Is the catalog number \u{201C}\(v)\u{201D} on the spine, sleeve, or label?"
        case .label: return "Is \u{201C}\(v)\u{201D} printed on the label or sleeve?"
        case .feature: return "Does the sleeve or record show \u{201C}\(Self.inches(v))\u{201D}?"
        case .decade: return "Which decade was this copy pressed in?"
        case .runout:
            if let side { return "Does the side \(side) runout include \u{201C}\(v)\u{201D}?" }
            return "Does either runout include \u{201C}\(v)\u{201D}?"
        case .runoutReading: return "Read me the \(side.map { "side \($0) " } ?? "")runout."
        case .note: return asking ?? v
        }
    }

    /// Discogs writes sizes like `7"`; inside quotes that reads as `“7"”`,
    /// and a voice says "7 quote", so they become "7-inch".
    static func inches(_ value: String) -> String {
        value.replacing(/(\d+(?:\.\d+)?)\s*(?:"|\u{201D}|\u{2033}|'')/) { "\($0.1)-inch" }
    }

    /// Where to look, set apart under the question.
    var hint: String? {
        switch kind {
        case .country: return "Look for \u{201C}Made in\u{2026}\u{201D} on the sleeve or label."
        case .pressingPlant: return "Look for the pressing plant on the sleeve or label."
        case .sleevePrinter: return "It\u{2019}s usually in small print on the back or the spine."
        // A decade, not a year. Represses often print only the album's original
        // ℗ year, and a wrong decade removes Nick's release, so the question
        // warns against it.
        case .decade: return "Not the \u{2117} year on the sleeve: skip if you\u{2019}re not sure."
        case .runoutReading: return "Etched in the smooth ring by the label."
        case .catalogNumber, .label, .feature, .runout, .note: return nil
        }
    }

    /// A short name for the evidence list, such as "Side A runout includes “MPO”".
    var summary: String {
        let v = value ?? ""
        switch kind {
        case .country: return "Country"
        case .pressingPlant: return "Pressed by"
        case .sleevePrinter: return "Sleeve printed by"
        case .catalogNumber: return "Catalog number \u{201C}\(v)\u{201D}"
        case .label: return "Label \u{201C}\(v)\u{201D}"
        case .feature: return "Shows \u{201C}\(Self.inches(v))\u{201D}"
        case .decade: return "Pressed in"
        case .runout: return "\(side.map { "Side \($0) runout" } ?? "Runout") includes \u{201C}\(v)\u{201D}"
        case .runoutReading: return side.map { "Side \($0) runout" } ?? "Runout"
        case .note: return v
        }
    }
}

/// For every detail, the answers each candidate could give. A candidate that
/// has no entry for a detail is unknown there, and survives any answer.
nonisolated enum DetailTable {
    typealias Table = [Detail: [Int: Set<String>]]

    static func build(_ candidates: [Candidate]) -> Table {
        var table: Table = [:]
        func add(_ detail: Detail, _ id: Int, _ answers: Set<String>) {
            guard !answers.isEmpty else { return }
            table[detail, default: [:]][id] = answers
        }

        // Choice details: each candidate lists the values it could have.
        for c in candidates {
            add(Detail(kind: .country), c.id, countries(c.release?.country ?? c.summary.country))
            add(Detail(kind: .pressingPlant), c.id, companies(c, role: "Pressed By"))
            add(Detail(kind: .sleevePrinter), c.id, companies(c, role: "Printed By"))
            let year = c.release?.year ?? c.summary.year.flatMap { Int($0) }
            if let year, year > 0 { add(Detail(kind: .decade), c.id, ["\(year / 10 * 10)s"]) }
        }

        // Yes/no details: a candidate answers yes when it lists the value and no
        // when it lists others but not this one.
        // Discogs often leaves out a label or logo that's on the sleeve, so a
        // release that doesn't list one can still answer yes.
        presence(.label, candidates.map { ($0.id, $0.labels) }, unlistedCanBeYes: true, into: &table)
        presence(.catalogNumber, candidates.map { ($0.id, $0.catalogNumbers) }, into: &table)
        presence(.feature, candidates.map { ($0.id, $0.features) }, into: &table)

        // Runouts: a candidate can list several variants per side and the record
        // has one of them, so it can answer yes if any variant has the token and
        // no if any variant lacks it.
        let runouts = candidates.compactMap { c in c.release.map { (c.id, runoutsBySide($0)) } }
        var tokensBySide: [String?: Set<String>] = [:]
        for (_, sides) in runouts {
            for (side, variants) in sides { tokensBySide[side, default: []].formUnion(variants.flatMap { $0 }) }
        }
        for (side, tokens) in tokensBySide {
            for token in tokens {
                let detail = Detail(kind: .runout, value: token, side: side)
                for (id, sides) in runouts {
                    guard let variants = sides[side] else { continue }
                    add(detail, id, Set(variants.map { $0.contains(token) ? Detail.yes : Detail.no }))
                }
            }
        }
        return table
    }

    /// Adds one yes/no detail per value. Keys are normalized, so "180g" and
    /// "180 Gram" are the same question.
    private static func presence(_ kind: Detail.Kind, _ lists: [(Int, [String])], unlistedCanBeYes: Bool = false, into table: inout Table) {
        var display: [String: String] = [:]
        let keyed = lists.map { id, values in
            (id, Set(values.map { value in
                let key = normalize(value)
                display[key] = display[key] ?? value
                return key
            }))
        }
        for (key, shown) in display {
            let detail = Detail(kind: kind, value: shown)
            for (id, keys) in keyed where !keys.isEmpty {
                table[detail, default: [:]][id] = keys.contains(key) ? [Detail.yes]
                    : unlistedCanBeYes ? [Detail.yes, Detail.no] : [Detail.no]
            }
        }
    }

    /// Runout tokens per side, one set per listed variant. Entries describing the
    /// label rather than the runout are left out.
    static func runoutsBySide(_ release: Release) -> [String?: [Set<String>]] {
        var sides: [String?: [Set<String>]] = [:]
        for id in release.identifiers ?? [] where id.type == "Matrix / Runout" {
            let description = (id.description ?? "").lowercased()
            if description.contains("label") { continue }
            let tokens = runoutTokens(id.value)
            if !tokens.isEmpty { sides[side(in: description), default: []].append(tokens) }
        }
        return sides
    }

    /// Words and numbers in a runout, uppercased, two characters or longer, such
    /// as "MPO" and "165018E1". Single characters are mostly side letters.
    static func runoutTokens(_ runout: String) -> Set<String> {
        Set(runout.uppercased()
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
            .filter { $0.count >= 2 })
    }

    /// "Runout side A, variant 1", "B side", "Runout A etched" → the side letter.
    static func side(in description: String) -> String? {
        let patterns = [#/side\s*([a-h])\b/#, #/\b([a-h])[\s-]*side\b/#, #/runout\s+([a-h])\b/#, #/^([a-h])\b/#]
        for pattern in patterns {
            if let match = description.firstMatch(of: pattern) { return match.1.uppercased() }
        }
        return nil
    }

    /// Lowercase, alphanumerics only, with common spelling differences folded:
    /// "½-Speed Mastered" and "1/2 Speed Master" both become "halfspeedmaster".
    static func normalize(_ value: String) -> String {
        var s = value.lowercased()
            .replacingOccurrences(of: "½", with: "half")
            .replacingOccurrences(of: "1/2", with: "half")
        s = s.replacing(#/(\d)\s*(grams?|gr|g)\b/#) { "\($0.1)g" }
        s = s.replacing(#/\b(master|remix)ed\b/#) { String($0.1) }
        return s.filter { $0.isLetter || $0.isNumber }
    }

    /// The countries a release's Discogs country could mean. Regions like
    /// "USA & Europe" become both; "Worldwide" and "Unknown" say nothing, so
    /// those releases survive any country answer.
    static func countries(_ value: String?) -> Set<String> {
        guard let value = clean(value), !["worldwide", "unknown"].contains(value.lowercased()) else { return [] }
        return Set(value.components(separatedBy: "&").compactMap { part in
            clean(part).map { $0 == "USA" ? "US" : $0 }
        })
    }

    /// Company names with this role, without Discogs' "(2)" suffixes.
    private static func companies(_ candidate: Candidate, role: String) -> Set<String> {
        Set((candidate.release?.companies ?? []).filter { $0.role == role }.compactMap { clean($0.name.replacing(#/\s\(\d+\)$/#, with: "")) })
    }

    private static func clean(_ value: String?) -> String? {
        let v = value?.trimmingCharacters(in: .whitespaces) ?? ""
        return v.isEmpty ? nil : v
    }
}
