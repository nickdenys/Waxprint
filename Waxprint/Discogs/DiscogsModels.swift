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
    /// The full-size cover (search results only); costs no extra request.
    var coverImage: String? = nil

    enum CodingKeys: String, CodingKey {
        case id, title, country, year, label, catno, format, thumb
        case coverImage = "cover_image"
    }

    var thumbURL: URL? { thumb.flatMap { URL(string: $0) } }
    /// The large cover when there is one, else the thumbnail.
    var coverURL: URL? { coverImage.flatMap { URL(string: $0) } ?? thumbURL }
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
    /// Free text by Discogs users; tells some near-identical pressings apart
    /// (“cat# on the inner sleeve”), and only Claude reads it.
    var notes: String? = nil
}

nonisolated struct SearchPage: Decodable, Sendable {
    let results: [SearchResult]
    let pagination: Pagination?
}

nonisolated struct Pagination: Decodable, Sendable {
    let pages: Int
}

nonisolated struct CollectionFolder: Decodable, Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    let count: Int
}

nonisolated struct FoldersPage: Decodable, Sendable {
    let folders: [CollectionFolder]
}

/// A notes field on a collection copy: Media Condition and Sleeve Condition
/// (dropdowns), Notes (textarea), and any custom fields Nick made.
nonisolated struct CollectionField: Decodable, Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    let type: String
    let position: Int
    let options: [String]?

    var isDropdown: Bool { type == "dropdown" }
}

nonisolated struct FieldsPage: Decodable, Sendable {
    let fields: [CollectionField]
}

/// One copy of a release in Nick's collection.
nonisolated struct CollectionInstance: Decodable, Hashable, Sendable {
    let id: Int
    let folderID: Int

    enum CodingKeys: String, CodingKey {
        case id = "instance_id"
        case folderID = "folder_id"
    }
}

nonisolated struct InstancesPage: Decodable, Sendable {
    let releases: [CollectionInstance]
}

nonisolated struct AddedInstance: Decodable, Sendable {
    let instanceID: Int

    enum CodingKeys: String, CodingKey {
        case instanceID = "instance_id"
    }
}

/// One album from `GET /database/search?type=master`.
nonisolated struct MasterResult: Decodable, Identifiable, Hashable, Sendable {
    let id: Int
    /// "Artist - Title".
    let title: String
    let year: String?
    /// The main release's format, such as ["Vinyl", "LP", "Album", "Mono"];
    /// tells the album from singles and EPs of the same name.
    let format: [String]?
    let country: String?
    let thumb: String?
    var coverImage: String? = nil

    enum CodingKeys: String, CodingKey {
        case id, title, year, format, country, thumb
        case coverImage = "cover_image"
    }

    var thumbURL: URL? { thumb.flatMap { URL(string: $0) } }
    var coverURL: URL? { coverImage.flatMap { URL(string: $0) } ?? thumbURL }
    var isLP: Bool { format?.contains("LP") ?? false }
}

nonisolated struct MasterSearchPage: Decodable, Sendable {
    let results: [MasterResult]
}

/// One version from `GET /masters/{id}/versions`.
nonisolated struct MasterVersion: Decodable, Sendable {
    let id: Int
    let title: String
    let label: String?
    let country: String?
    /// Such as "LP, Album, Mono".
    let format: String?
    let catno: String?
    /// "1964" or "1964-07-10".
    let released: String?
    let thumb: String?

    /// The same shape as a search result, so the engine treats both alike.
    var searchResult: SearchResult {
        SearchResult(
            id: id, title: title, country: country,
            year: released.map { String($0.prefix(4)) }.flatMap { $0 == "0" || $0.isEmpty ? nil : $0 },
            label: label.map { [$0] }, catno: catno,
            format: format.map { $0.components(separatedBy: ", ") }, thumb: thumb
        )
    }
}

nonisolated struct VersionsPage: Decodable, Sendable {
    let pagination: Pagination
    let versions: [MasterVersion]
}
