import Foundation
import XCTest
@testable import StarterCore

final class ShiftReminderPlanTests: XCTestCase {
    private let opening = Date(timeIntervalSince1970: 1_700_000_000)

    func testEightMinutesInDevAndEightHoursInRelease() throws {
        let plan = ShiftReminderPlan(shiftID: "shift", openedAt: opening)
        XCTAssertEqual(plan.due(at: 8, in: .minutes), opening.addingTimeInterval(480))
        XCTAssertEqual(plan.due(at: 8, in: .hours), opening.addingTimeInterval(28_800))
        XCTAssertEqual(plan.due(at: 0, in: .minutes), opening.addingTimeInterval(60))
        XCTAssertEqual(plan.due(at: 25, in: .hours), opening.addingTimeInterval(86_400))
    }

    func testTimingTracksServerOpeningAndSnoozeFromActionTime() throws {
        var plan = ShiftReminderPlan(shiftID: "shift", openedAt: opening)
        plan.openedAt = opening.addingTimeInterval(30)
        XCTAssertEqual(plan.due(at: 8, in: .minutes), opening.addingTimeInterval(510))
        let tapped = opening.addingTimeInterval(540)
        plan.scheduledFor = try XCTUnwrap(plan.due(at: 8, in: .minutes))
        let original = try XCTUnwrap(plan.scheduledFor)
        XCTAssertTrue(plan.matches(shiftID: "shift", dueUnix: original.timeIntervalSince1970))
        XCTAssertFalse(plan.matches(shiftID: "previous-shift", dueUnix: original.timeIntervalSince1970))
        plan.snooze(from: tapped, minutes: 5)
        XCTAssertEqual(plan.due(at: 8, in: .minutes), tapped.addingTimeInterval(300))
        XCTAssertFalse(plan.matches(shiftID: "shift", dueUnix: original.timeIntervalSince1970))
    }

    func testCancelPersistsForSameShiftAndDoesNotMuteNextShift() throws {
        var plan = ShiftReminderPlan(shiftID: "old", openedAt: opening)
        plan.snooze(from: opening, minutes: 1)
        plan.cancel()
        plan.snooze(from: opening, minutes: 1)
        XCTAssertNil(plan.due(at: 8, in: .hours))
        XCTAssertNil(plan.snoozedUntil)
        let restored = try JSONDecoder().decode(ShiftReminderPlan.self, from: JSONEncoder().encode(plan))
        XCTAssertTrue(restored.muted)
        XCTAssertEqual(restored, plan)
        XCTAssertNotNil(ShiftReminderPlan(shiftID: "new", openedAt: opening).due(at: 8, in: .hours))
    }
}
