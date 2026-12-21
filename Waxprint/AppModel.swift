import Foundation
import Observation

/// App-wide state: one Discogs client, so every screen shares its rate limiter.
@Observable
final class AppModel {
    private(set) var discogs: DiscogsClient?
    /// Nil without an Anthropic key; narrowing then ends on Can't tell apart
    /// where Claude would have compared the notes.
    private(set) var claude: ClaudeClient?
    /// Loaded once per launch (ADR 6).
    private(set) var folders: [CollectionFolder] = []
    private(set) var fields: [CollectionField] = []
    private(set) var collectionError: String?
    /// One per release, kept for the launch so a retry after leaving the
    /// add screen still knows an add was attempted (ADR 6).
    private var adders: [Int: CollectionAdder] = [:]

    init() {
        reloadKeys()
    }

    /// Call after the token changes in Settings.
    func reloadKeys() {
        var token = Keychain.string(for: Keychain.discogsToken)
        #if DEBUG
        // Simulator runs: `SIMCTL_CHILD_DISCOGS_TOKEN=… xcrun simctl launch …`
        token = token ?? ProcessInfo.processInfo.environment["DISCOGS_TOKEN"]
        #endif
        discogs = token.map { DiscogsClient(token: $0) }
        var key = Keychain.string(for: Keychain.anthropicAPIKey)
        #if DEBUG
        key = key ?? ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"]
        #endif
        claude = key.flatMap { $0.isEmpty ? nil : ClaudeClient(apiKey: $0) }
        adders = [:]
        folders = []
        fields = []
    }

    /// The saved Discogs username, looked up once when it isn't saved yet (ADR 2).
    func username() async throws -> String {
        if let saved = UserDefaults.standard.string(forKey: "discogsUsername"), !saved.isEmpty { return saved }
        guard let discogs else { throw DiscogsError.missingToken }
        let name = try await discogs.identity().username
        UserDefaults.standard.set(name, forKey: "discogsUsername")
        return name
    }

    /// Folders and fields, once per launch.
    func loadCollectionIfNeeded() async {
        guard folders.isEmpty, let discogs else { return }
        do {
            let user = try await username()
            async let loadedFolders = discogs.folders(user: user)
            async let loadedFields = discogs.fields(user: user)
            (folders, fields) = try await (loadedFolders, loadedFields)
            collectionError = nil
        } catch {
            collectionError = error.localizedDescription
        }
    }

    func adder(for releaseID: Int) async throws -> CollectionAdder {
        if let adder = adders[releaseID] { return adder }
        guard let discogs else { throw DiscogsError.missingToken }
        let user = try await username()
        if let adder = adders[releaseID] { return adder }
        let adder = CollectionAdder(client: discogs, username: user, releaseID: releaseID)
        adders[releaseID] = adder
        return adder
    }

    /// Looks up the username on launch; Settings shows it through
    /// `@AppStorage("discogsUsername")`.
    func loadUsernameIfNeeded() async {
        _ = try? await username()
    }
}
