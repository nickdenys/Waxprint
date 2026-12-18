import Foundation

nonisolated struct DiscogsIdentity: Decodable, Sendable {
    let id: Int
    let username: String
}

/// One release from `GET /database/search`.
nonisolated struct SearchResult: Decodable, Identifiable, Hashable, Sendable {
    let id: Int
    /// "Artist - Title", as Discogs returns it.
    let title: String
    let country: String?
    let year: String?
    let label: [String]?
    let catno: String?
    let format: [String]?
    let thumb: String?

    var thumbURL: URL? { thumb.flatMap { URL(string: $0) } }
    var discogsURL: URL { URL(string: "https://www.discogs.com/release/\(id)")! }
}

nonisolated struct SearchPage: Decodable, Sendable {
    let results: [SearchResult]
}
