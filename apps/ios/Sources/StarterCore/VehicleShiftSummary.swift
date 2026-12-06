import Foundation

/// Aggregates only completed shifts. Active rows are counted but never projected into totals.
public struct VehicleShiftSummary: Equatable, Sendable {
    public struct Entry: Sendable {
        public let openedAt: Date
        public let closedAt: Date?
        public let startKm: Int
        public let endKm: Int?

        public init(openedAt: Date, closedAt: Date?, startKm: Int, endKm: Int?) {
            self.openedAt = openedAt
            self.closedAt = closedAt
            self.startKm = startKm
            self.endKm = endKm
        }
    }

    public let completedCount: Int
    public let activeCount: Int
    public let completedMinutes: Int
    public let completedKilometers: Int
    public let incompleteDistanceCount: Int

    public init(_ entries: [Entry]) {
        var completed = 0, active = 0, kilometers = 0, incomplete = 0
        var totalSeconds: TimeInterval = 0
        for entry in entries {
            guard let end = entry.closedAt else { active += 1; continue }
            completed += 1
            totalSeconds += Self.elapsedSeconds(from: entry.openedAt, to: end)
            if let distance = VehicleShiftDistance.kilometers(start: entry.startKm, end: entry.endKm) {
                kilometers += distance
            } else {
                incomplete += 1
            }
        }
        completedCount = completed
        activeCount = active
        completedMinutes = Int(totalSeconds / 60)
        completedKilometers = kilometers
        incompleteDistanceCount = incomplete
    }

    public static func elapsedMinutes(from start: Date, to end: Date) -> Int {
        Int(elapsedSeconds(from: start, to: end) / 60)
    }

    private static func elapsedSeconds(from start: Date, to end: Date) -> TimeInterval {
        let seconds = end.timeIntervalSince(start)
        guard seconds.isFinite, seconds > 0 else { return 0 }
        // Clamp invalid far-future timestamps while keeping all supported shift durations.
        return min(seconds, 6_000_000_000)
    }

    public static func elapsedLabel(from start: Date, to end: Date) -> String {
        durationLabel(minutes: elapsedMinutes(from: start, to: end))
    }

    public static func durationLabel(minutes: Int) -> String {
        let minutes = max(0, minutes)
        if minutes < 60 { return "\(minutes.formatted()) דק׳" }
        return "\((minutes / 60).formatted()) ש׳ \((minutes % 60).formatted()) דק׳"
    }
}
