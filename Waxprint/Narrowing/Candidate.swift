import Foundation

/// A release that could still be Nick's record: the search result, plus its full
/// details once they're loaded.
nonisolated struct Candidate: Identifiable, Hashable, Sendable {
    let summary: SearchResult
    var release: Release?

    var id: Int { summary.id }

    /// Label names as printed: Discogs' "Ode Records (2)" becomes "Ode Records".
    var labels: [String] {
        let names = release.map { ($0.labels ?? []).map(\.name) } ?? (summary.label ?? [])
        return names.map { $0.replacing(#/\s\(\d+\)$/#, with: "") }
    }

    var catalogNumbers: [String] {
        let all = release.map { ($0.labels ?? []).compactMap(\.catno) } ?? [summary.catno].compactMap { $0 }
        return all.filter { !$0.isEmpty && $0.lowercased() != "none" }
    }

    /// Format descriptions and free text Nick can see, such as "180 Gram" or
    /// "Red With Black Splatter". Descriptions that can't be seen on the record,
    /// such as "Reissue", are left out.
    var features: [String] {
        let raw: [String]
        if let formats = release?.formats {
            raw = formats.flatMap { ($0.descriptions ?? []) + ($0.text ?? "").split(separator: ",").map(String.init) }
        } else {
            raw = summary.format ?? []
        }
        return raw
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !Self.unseen.contains($0.lowercased()) }
    }

    private static let unseen: Set<String> = ["vinyl", "lp", "album", "reissue", "repress", "remastered", "unofficial release", "compilation"]
}
