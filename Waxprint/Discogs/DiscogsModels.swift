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

/// One release from `GET /releases/{id}`, with the details that tell pressings apart.
nonisolated struct Release: Decodable, Identifiable, Hashable, Sendable {
    struct Label: Decodable, Hashable, Sendable {
        let name: String
        let catno: String?
    }

    struct Format: Decodable, Hashable, Sendable {
        let name: String
        let descriptions: [String]?
        /// Free text, where the vinyl color usually is, such as "Red Transparent".
        let text: String?
    }

    struct Identifier: Decodable, Hashable, Sendable {
        /// Such as "Barcode" or "Matrix / Runout".
        let type: String
        let value: String
        /// Such as "Runout side A, variant 1".
        let description: String?
    }

    struct Company: Decodable, Hashable, Sendable {
        let name: String
        /// Such as "Pressed By".
        let role: String

        enum CodingKeys: String, CodingKey {
            case name
            case role = "entity_type_name"
        }
    }

    let id: Int
    let title: String
    let country: String?
    let year: Int?
    let labels: [Label]?
    let formats: [Format]?
    let identifiers: [Identifier]?
    let companies: [Company]?
}

nonisolated struct SearchPage: Decodable, Sendable {
    let results: [SearchResult]
}
