import Foundation

/// What the result screens show about one candidate, from its details when
/// they're loaded and its search data otherwise.
struct ReleaseInfo {
    let candidate: Candidate

    var artist: String? { Vocabulary.artistAndTitle(candidate.summary.title).artist }
    var title: String { Vocabulary.artistAndTitle(candidate.summary.title).title }
    var country: String? { (candidate.release?.country ?? candidate.summary.country).flatMap { $0.isEmpty ? nil : $0 } }
    var year: String? {
        if let year = candidate.release?.year, year > 0 { return String(year) }
        return candidate.summary.year.flatMap { $0.isEmpty || $0 == "0" ? nil : $0 }
    }
    var label: String? { candidate.labels.first }
    var catalogNumber: String? { candidate.catalogNumbers.first }
    var format: String? { candidate.features.isEmpty ? nil : candidate.features.joined(separator: ", ") }
    var pressingPlant: String? { company("Pressed By") }
    var sleevePrinter: String? { company("Printed By") }

    /// "UK · 1979 · NGR 1041".
    var line: String {
        [Vocabulary.countryCode(country), year, catalogNumber].compactMap { $0 }.joined(separator: " \u{00B7} ")
    }

    /// Each side's first listed runout, as Discogs writes it.
    var runouts: [(side: String?, value: String)] {
        var seen: Set<String?> = []
        var out: [(String?, String)] = []
        for id in candidate.release?.identifiers ?? [] where id.type == "Matrix / Runout" {
            let description = (id.description ?? "").lowercased()
            guard !description.contains("label") else { continue }
            let side = DetailTable.side(in: description)
            if seen.insert(side).inserted { out.append((side, id.value)) }
        }
        return out.sorted { ($0.0 ?? "") < ($1.0 ?? "") }
    }

    /// Every fact, named, for working out what differs between releases.
    var facts: [(name: String, value: String)] {
        var all: [(String, String?)] = [
            ("country", country), ("year", year), ("label", label), ("catalog number", catalogNumber),
            ("format", format), ("pressing plant", pressingPlant), ("sleeve printer", sleevePrinter),
        ]
        all += runouts.map { (($0.side.map { "side \($0) runout" } ?? "runout"), $0.value) }
        return all.compactMap { name, value in value.map { (name, $0) } }
    }

    private func company(_ role: String) -> String? {
        candidate.release?.companies?.first { $0.role == role }?.name.replacing(#/\s\(\d+\)$/#, with: "")
    }
}

/// The facts that differ between releases left side by side, and the ones that don't.
struct Differences {
    struct Row {
        let name: String
        /// One value per release, in order; nil where Discogs doesn't say.
        let values: [String?]
        var isCode: Bool { name.contains("runout") || name == "catalog number" }
    }

    let differing: [Row]
    let same: [String]

    init(_ candidates: [Candidate]) {
        let infos = candidates.map { ReleaseInfo(candidate: $0).facts }
        var names: [String] = []
        for facts in infos { for fact in facts where !names.contains(fact.name) { names.append(fact.name) } }
        var differing: [Row] = [], same: [String] = []
        for name in names {
            let values = infos.map { facts in facts.first { $0.name == name }?.value }
            if Set(values).count > 1 { differing.append(Row(name: name, values: values)) } else { same.append(name) }
        }
        self.differing = differing
        self.same = same
    }

    /// Words in a runout that the others don't share, to highlight.
    static func unshared(_ value: String, among values: [String?]) -> Set<String> {
        let others = values.compactMap { $0 }.filter { $0 != value }.map { Set($0.split(separator: " ").map(String.init)) }
        return Set(value.split(separator: " ").map(String.init).filter { word in others.contains { !$0.contains(word) } })
    }
}
