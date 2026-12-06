import Foundation
import XCTest
@testable import StarterCore

final class VehicleShiftSummaryTests: XCTestCase {
    func testCountsOnlyCompletedHistoryForDistanceAndTime() {
        let from = Date(timeIntervalSince1970: 500_000)
        let summary = VehicleShiftSummary([
            .init(openedAt: from, closedAt: from.addingTimeInterval(70 * 60), startKm: 10, endKm: 50),
            .init(openedAt: from, closedAt: from.addingTimeInterval(20 * 60), startKm: 70, endKm: nil),
            .init(openedAt: from, closedAt: from.addingTimeInterval(10 * 60), startKm: 70, endKm: 70),
            .init(openedAt: from, closedAt: nil, startKm: 500, endKm: 900)
        ])
        XCTAssertEqual(summary.completedCount, 3)
        XCTAssertEqual(summary.activeCount, 1)
        XCTAssertEqual(summary.completedMinutes, 100)
        XCTAssertEqual(summary.completedKilometers, 40)
        XCTAssertEqual(summary.incompleteDistanceCount, 1)
    }

    func testCompletedTimeAggregatesBeforeRounding() {
        let start = Date(timeIntervalSince1970: 500_000)
        let short = VehicleShiftSummary.Entry(openedAt: start, closedAt: start.addingTimeInterval(40),
                                              startKm: 10, endKm: 12)
        XCTAssertEqual(VehicleShiftSummary([short, short]).completedMinutes, 1)
    }

    func testFutureServerTimeDoesNotDisplayNegativeElapsedTime() {
        let from = Date(timeIntervalSince1970: 500_000)
        XCTAssertEqual(VehicleShiftSummary.elapsedMinutes(from: from, to: from.addingTimeInterval(-10)), 0)
        XCTAssertEqual(VehicleShiftSummary.elapsedMinutes(from: from, to: from.addingTimeInterval(62)), 1)
        XCTAssertEqual(VehicleShiftSummary.elapsedMinutes(from: from, to: from.addingTimeInterval(3599)), 59)
    }
}
