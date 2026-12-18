import Foundation
import Synchronization
import Testing
@testable import Waxprint

struct DiscogsClientTests {
    @Test func overlappingRequestsStayWithinTheLimit() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubDiscogs.self]
        var limiter = RateLimiter()
        limiter.limit = 2
        limiter.window = 1
        let client = DiscogsClient(token: "test", session: URLSession(configuration: config), limiter: limiter)

        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<5 {
                group.addTask { _ = try await client.releases(barcode: "0602567098348") }
            }
            try await group.waitForAll()
        }

        let times = StubDiscogs.requestTimes.withLock { $0 }.sorted()
        #expect(times.count == 5)
        // At most 2 requests in any 1-second window: each request goes out a
        // window after the one two before it. The stub sees them after a
        // delivery delay that varies by about 0.1 s, while the race this
        // guards against sends them together, about 0 s apart.
        for i in 2..<times.count {
            #expect(times[i].timeIntervalSince(times[i - 2]) >= 0.5)
        }
    }
}

/// Answers every request with an empty search page and records when it arrived.
nonisolated final class StubDiscogs: URLProtocol {
    static let requestTimes = Mutex<[Date]>([])

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.requestTimes.withLock { $0.append(.now) }
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(#"{"results":[]}"#.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

struct RateLimiterTests {
    let start = Date(timeIntervalSinceReferenceDate: 0)

    @Test func allowsFiftyPerRollingMinuteThenWaitsForTheOldest() {
        var limiter = RateLimiter()
        // 50 requests spread over the first 49 seconds.
        for second in 0..<50 {
            let now = start + Double(second)
            #expect(limiter.delay(at: now) == 0)
            limiter.recordRequest(at: now)
        }
        // At 50 s the 51st must wait until the first one is 60 s old.
        #expect(limiter.delay(at: start + 50) == 10)
        // At 60 s the first request has left the window, so one more fits, but not two.
        #expect(limiter.delay(at: start + 60) == 0)
        limiter.recordRequest(at: start + 60)
        #expect(limiter.delay(at: start + 60) == 1)
    }

    @Test func backsOffOnceWhenDiscogsReportsFewRequestsLeft() {
        var limiter = RateLimiter()
        limiter.recordRequest(at: start)
        limiter.recordResponse(remaining: 11)
        #expect(limiter.delay(at: start + 1) == 0)

        limiter.recordResponse(remaining: 10)
        #expect(limiter.delay(at: start + 1) == 6)
        // The next attempt goes out and gets a fresh count.
        #expect(limiter.delay(at: start + 7) == 0)
    }

    @Test func pausesAWholeWindowAfterA429() {
        var limiter = RateLimiter()
        limiter.recordRequest(at: start)
        limiter.recordRateLimited(at: start + 1)
        #expect(limiter.delay(at: start + 31) == 30)
        #expect(limiter.delay(at: start + 61) == 0)
    }
}
