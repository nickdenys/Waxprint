import Foundation
import Testing
@testable import Waxprint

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
}
