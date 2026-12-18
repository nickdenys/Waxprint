import Foundation

enum DiscogsError: LocalizedError {
    case missingToken
    case unauthorized
    case http(Int)

    var errorDescription: String? {
        switch self {
        case .missingToken: "Add your Discogs token in Settings."
        case .unauthorized: "Discogs rejected the token. Check it in Settings."
        case .http(let status): "Discogs returned an error (\(status))."
        }
    }
}

/// Talks to the Discogs API with Nick's personal token (ADR 2), throttled under
/// 50 requests per rolling minute (ADR 4).
actor DiscogsClient {
    static let userAgent = "Waxprint/0.1 +https://github.com/nickdenys/Waxprint"
    private static let baseURL = URL(string: "https://api.discogs.com")!

    private let token: String
    private let session: URLSession
    private var limiter: RateLimiter

    init(token: String, session: URLSession = .shared, limiter: RateLimiter = RateLimiter()) {
        self.token = token
        self.session = session
        self.limiter = limiter
    }

    func identity() async throws -> DiscogsIdentity {
        try await get("oauth/identity")
    }

    /// Vinyl releases whose barcode matches the scanned one.
    func releases(barcode: String) async throws -> [SearchResult] {
        let page: SearchPage = try await get("database/search", query: [
            URLQueryItem(name: "barcode", value: barcode),
            URLQueryItem(name: "type", value: "release"),
            URLQueryItem(name: "format", value: "Vinyl"),
            URLQueryItem(name: "per_page", value: "100"),
        ])
        return page.results
    }

    /// Vinyl releases with this catalog number, as on the spine or label.
    /// Discogs also returns near matches ("PMC 1230" finds "PCS 1230"); those
    /// are dropped when any release has exactly this number.
    func releases(catalogNumber: String) async throws -> [SearchResult] {
        var results: [SearchResult] = []
        var page = 1
        while true {
            let response: SearchPage = try await get("database/search", query: [
                URLQueryItem(name: "catno", value: catalogNumber),
                URLQueryItem(name: "type", value: "release"),
                URLQueryItem(name: "format", value: "Vinyl"),
                URLQueryItem(name: "per_page", value: "100"),
                URLQueryItem(name: "page", value: String(page)),
            ])
            results += response.results
            guard page < response.pagination?.pages ?? 1, page < 5 else { break }
            page += 1
        }
        return Self.exactCatalogNumber(catalogNumber, in: results)
    }

    static func exactCatalogNumber(_ catalogNumber: String, in results: [SearchResult]) -> [SearchResult] {
        let key = DetailTable.normalize(catalogNumber)
        let exact = results.filter { DetailTable.normalize($0.catno ?? "") == key }
        return exact.isEmpty ? results : exact
    }

    /// Albums (Discogs masters) matching an artist and title.
    func masters(artist: String, title: String) async throws -> [MasterResult] {
        let page: MasterSearchPage = try await get("database/search", query: [
            URLQueryItem(name: "type", value: "master"),
            URLQueryItem(name: "artist", value: artist),
            URLQueryItem(name: "release_title", value: title),
            URLQueryItem(name: "format", value: "Vinyl"),
            URLQueryItem(name: "per_page", value: "20"),
        ])
        return page.results
    }

    /// Every vinyl version of a master, 100 per request (ADR 4: a few requests
    /// even for the biggest albums, with no details loaded yet).
    func vinylVersions(masterID: Int) async throws -> [SearchResult] {
        var versions: [SearchResult] = []
        var page = 1
        while true {
            let response: VersionsPage = try await get("masters/\(masterID)/versions", query: [
                URLQueryItem(name: "format", value: "Vinyl"),
                URLQueryItem(name: "per_page", value: "100"),
                URLQueryItem(name: "page", value: String(page)),
            ])
            versions += response.versions.map(\.searchResult)
            guard page < response.pagination.pages, page < 20 else { return versions }
            page += 1
        }
    }

    /// Full release details (runouts, companies, formats), cached on disk so a
    /// release is never loaded twice (ADR 4).
    func release(id: Int) async throws -> Release {
        let file = Self.releaseCache.appending(path: "\(id).json")
        if let data = try? Data(contentsOf: file), let release = try? JSONDecoder().decode(Release.self, from: data) {
            return release
        }
        let data = try await getData("releases/\(id)")
        let release = try JSONDecoder().decode(Release.self, from: data)
        try? FileManager.default.createDirectory(at: Self.releaseCache, withIntermediateDirectories: true)
        try? data.write(to: file)
        return release
    }

    private static let releaseCache = URL.cachesDirectory.appending(path: "releases")

    // MARK: Collection (ADR 6)

    func folders(user: String) async throws -> [CollectionFolder] {
        let page: FoldersPage = try await get("users/\(user)/collection/folders")
        return page.folders
    }

    func fields(user: String) async throws -> [CollectionField] {
        let page: FieldsPage = try await get("users/\(user)/collection/fields")
        return page.fields.sorted { $0.position < $1.position }
    }

    /// Nick's copies of this release already in his collection.
    func instances(user: String, releaseID: Int) async throws -> [CollectionInstance] {
        let page: InstancesPage = try await get("users/\(user)/collection/releases/\(releaseID)")
        return page.releases
    }

    /// Adds a copy to a folder and returns its instance ID.
    func add(user: String, folderID: Int, releaseID: Int) async throws -> Int {
        let data = try await getData("users/\(user)/collection/folders/\(folderID)/releases/\(releaseID)", method: "POST")
        return try JSONDecoder().decode(AddedInstance.self, from: data).instanceID
    }

    func setField(user: String, folderID: Int, releaseID: Int, instanceID: Int, fieldID: Int, value: String) async throws {
        let path = "users/\(user)/collection/folders/\(folderID)/releases/\(releaseID)/instances/\(instanceID)/fields/\(fieldID)"
        _ = try await getData(path, method: "POST", body: try JSONEncoder().encode(["value": value]))
    }

    private func get<T: Decodable>(_ path: String, query: [URLQueryItem] = []) async throws -> T {
        try JSONDecoder().decode(T.self, from: await getData(path, query: query))
    }

    private func getData(_ path: String, query: [URLQueryItem] = [], method: String = "GET", body: Data? = nil) async throws -> Data {
        var url = Self.baseURL.appending(path: path)
        if !query.isEmpty { url.append(queryItems: query) }
        var request = URLRequest(url: url)
        request.httpMethod = method
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        request.setValue("Discogs token=\(token)", forHTTPHeaderField: "Authorization")
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")

        for _ in 0..<3 {
            // Other requests run while this one sleeps, so check again after every
            // wait, and record the request before the next suspension point.
            while case let wait = limiter.delay(at: .now), wait > 0 {
                try await Task.sleep(for: .seconds(wait))
            }
            limiter.recordRequest(at: .now)

            let (data, response) = try await session.data(for: request)
            let http = response as! HTTPURLResponse
            let remaining = http.value(forHTTPHeaderField: "X-Discogs-Ratelimit-Remaining").flatMap { Int($0) }
            switch http.statusCode {
            case 200..<300:
                limiter.recordResponse(remaining: remaining)
                return data
            case 429:
                limiter.recordRateLimited(at: .now)
            case 401, 403:
                throw DiscogsError.unauthorized
            default:
                throw DiscogsError.http(http.statusCode)
            }
        }
        throw DiscogsError.http(429)
    }
}
