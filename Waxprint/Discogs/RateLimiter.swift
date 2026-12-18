import Foundation

/// Keeps Waxprint under Discogs' 60 requests per rolling minute (ADR 4).
/// It allows `limit` requests in any `window`, backs off when Discogs reports
/// through `X-Discogs-Ratelimit-Remaining` that few are left, and pauses a whole
/// window after a 429.
nonisolated struct RateLimiter {
    var limit = 50
    var window: TimeInterval = 60
    /// Back off when Discogs says this many requests or fewer are left,
    /// which happens when something else uses the same token.
    var reserve = 10

    private var sent: [Date] = []
    private var serverRemaining: Int?
    private var pausedUntil: Date?

    /// Seconds to wait before the next request may go out; 0 means send now.
    mutating func delay(at now: Date) -> TimeInterval {
        if let pausedUntil, pausedUntil > now {
            return pausedUntil.timeIntervalSince(now)
        }
        sent.removeAll { now.timeIntervalSince($0) >= window }
        if sent.count >= limit {
            return window - now.timeIntervalSince(sent[0])
        }
        if let remaining = serverRemaining, remaining <= reserve {
            // Discogs' count only updates with the next response, so wait once and try again.
            serverRemaining = nil
            return window / 10
        }
        return 0
    }

    mutating func recordRequest(at now: Date) {
        sent.append(now)
    }

    mutating func recordResponse(remaining: Int?) {
        serverRemaining = remaining
    }

    /// Discogs answered 429: its rolling window is full, so wait all of ours.
    mutating func recordRateLimited(at now: Date) {
        pausedUntil = now + window
    }
}
