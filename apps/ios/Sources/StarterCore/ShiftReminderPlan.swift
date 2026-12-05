import Foundation

/// Local timing only. A reminder action never changes the server-side shift.
public struct ShiftReminderPlan: Codable, Equatable, Sendable {
    public enum Unit: Sendable {
        case minutes, hours

        public func seconds(for units: Int) -> TimeInterval {
            TimeInterval(min(24, max(1, units))) * (self == .minutes ? 60 : 3_600)
        }
    }

    public let shiftID: String
    public var openedAt: Date
    public private(set) var muted = false
    public private(set) var snoozedUntil: Date?
    public var scheduledFor: Date?

    public init(shiftID: String, openedAt: Date) {
        self.shiftID = shiftID
        self.openedAt = openedAt
    }

    public func due(at units: Int, in unit: Unit) -> Date? {
        guard !muted else { return nil }
        return snoozedUntil ?? openedAt.addingTimeInterval(unit.seconds(for: units))
    }

    public mutating func snooze(from now: Date, minutes: Int) {
        guard !muted else { return }
        snoozedUntil = now.addingTimeInterval(TimeInterval(min(60, max(1, minutes))) * 60)
        scheduledFor = nil
    }

    public mutating func cancel() {
        muted = true
        snoozedUntil = nil
        scheduledFor = nil
    }

    public func matches(shiftID: String, dueUnix: TimeInterval) -> Bool {
        self.shiftID == shiftID && !muted &&
            scheduledFor.map { abs($0.timeIntervalSince1970 - dueUnix) < 0.01 } == true
    }
}
