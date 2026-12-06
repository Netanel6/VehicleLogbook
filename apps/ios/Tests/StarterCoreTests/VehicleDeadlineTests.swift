import Foundation
import XCTest
@testable import StarterCore

final class VehicleDeadlineTests: XCTestCase {
    @MainActor
    func testHungCallbackCannotKeepArrivalBusyAfterDeadline() async throws {
        let callback = DeferredCallback()
        do {
            _ = try await VehicleDeadline.run(after: .milliseconds(40)) {
                await callback.wait()
            }
            XCTFail("A pending SDK callback must not block the caller")
        } catch VehicleDeadline.expired {
            XCTAssertTrue(callback.installed)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
        // A late SDK callback must not resume the outer continuation twice.
        callback.deliver()
        let next = try await VehicleDeadline.run(after: .seconds(1)) { 42 }
        XCTAssertEqual(next, 42)
    }

    @MainActor
    func testCancellationDoesNotWaitForAnUncooperativeSDK() async throws {
        let callback = DeferredCallback()
        let task = Task {
            try await VehicleDeadline.run(after: .seconds(3)) {
                await callback.wait()
            }
        }
        let limit = ContinuousClock.now.advanced(by: .seconds(1))
        while !callback.installed && ContinuousClock.now < limit { await Task.yield() }
        XCTAssertTrue(callback.installed)
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch is CancellationError {}
        callback.deliver()
    }

    @MainActor
    func testImmediateSuccessAndFailureRemainDistinct() async throws {
        let actual = try await VehicleDeadline.run(after: .seconds(1)) { "confirmed" }
        XCTAssertEqual(actual, "confirmed")
        do {
            _ = try await VehicleDeadline.run(after: .seconds(1)) {
                throw CocoaError(.fileReadUnknown)
            } as String
            XCTFail("Expected SDK error")
        } catch let error as CocoaError {
            XCTAssertEqual(error.code, .fileReadUnknown)
        }
    }
}

@MainActor
private final class DeferredCallback {
    private var continuation: CheckedContinuation<Int, Never>?
    var installed: Bool { continuation != nil }

    func wait() async -> Int {
        await withCheckedContinuation { continuation = $0 }
    }

    func deliver() {
        let callback = continuation
        continuation = nil
        callback?.resume(returning: 1)
    }
}
