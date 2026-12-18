import Foundation
import Observation

/// App-wide state: one Discogs client, so every screen shares its rate limiter.
@Observable
final class AppModel {
    private(set) var discogs: DiscogsClient?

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
    }
}
