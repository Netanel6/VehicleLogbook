import XCTest
@testable import StarterCore

final class SessionReadCacheTests: XCTestCase {
    private enum ReadFailure: Error { case network }

    @MainActor
    func testHitsExpiryAndInvalidation() async throws {
        var instant = ContinuousClock.now
        let cache = SessionReadCache<String, Int>(ttl: .seconds(10), maxEntries: 3, maxCost: 3, now: { instant })
        var reads = 0
        let fetch: @MainActor () async throws -> Int = { reads += 1; return reads }
        let first = try await cache.value(for: "cover", load: fetch)
        let duplicate = try await cache.value(for: "cover", load: fetch)
        XCTAssertEqual(first, 1)
        XCTAssertEqual(duplicate, 1)
        instant = instant.advanced(by: .seconds(10))
        let newRead = try await cache.value(for: "cover", load: fetch)
        XCTAssertEqual(newRead, 2)
        cache.invalidate("cover")
        let afterUpload = try await cache.value(for: "cover", load: fetch)
        XCTAssertEqual(afterUpload, 3)
        cache.clear()
        let afterSignOut = try await cache.value(for: "cover", load: fetch)
        XCTAssertEqual(afterSignOut, 4)
    }

    @MainActor
    func testConcurrentLoadsShareOneRequest() async throws {
        let cache = SessionReadCache<String, Int>(ttl: .seconds(30), maxEntries: 3, maxCost: 3)
        var reads = 0
        let fetch: @MainActor () async throws -> Int = {
            reads += 1
            try await Task.sleep(for: .milliseconds(30))
            return 25
        }
        async let thumbnail = cache.value(for: "cover", load: fetch)
        async let gallery = cache.value(for: "cover", load: fetch)
        let fetched = try await [thumbnail, gallery]
        XCTAssertEqual(fetched, [25, 25])
        XCTAssertEqual(reads, 1)
    }

    @MainActor
    func testFailedReadCanRetryAndMemoryCostIsBounded() async throws {
        let cache = SessionReadCache<String, Int>(ttl: .seconds(30), maxEntries: 3, maxCost: 4)
        do {
            _ = try await cache.value(for: "failed") { throw ReadFailure.network }
            XCTFail("The failed fetch must reach its caller.")
        } catch ReadFailure.network {}
        let retry = try await cache.value(for: "failed") { 1 }
        XCTAssertEqual(retry, 1)
        _ = try await cache.value(for: "one", cost: { $0 }) { 3 }
        _ = try await cache.value(for: "two", cost: { $0 }) { 3 }
        let evicted = try await cache.value(for: "one") { 4 }
        XCTAssertEqual(evicted, 4)
        let large = try await cache.value(for: "large", cost: { $0 }) { 8 }
        XCTAssertEqual(large, 8)
        let uncached = try await cache.value(for: "large", cost: { $0 }) { 7 }
        XCTAssertEqual(uncached, 7)
    }

    @MainActor
    func testClearingSessionDiscardsInFlightResultEvenIfLoaderIgnoresCancellation() async throws {
        let cache = SessionReadCache<String, Int>(ttl: .seconds(30), maxEntries: 3, maxCost: 3)
        var release: CheckedContinuation<Int, Never>?
        let pending = Task { try await cache.value(for: "cover") {
            await withCheckedContinuation { release = $0 }
        } }
        while release == nil { await Task.yield() }
        cache.clear()
        let fresh = try await cache.value(for: "cover") { 42 }
        XCTAssertEqual(fresh, 42)
        release?.resume(returning: 13)
        do {
            _ = try await pending.value
            XCTFail("Old private media must not be returned after clearing the session.")
        } catch is CancellationError {}
        let retained = try await cache.value(for: "cover") { 0 }
        XCTAssertEqual(retained, 42)
    }
}
