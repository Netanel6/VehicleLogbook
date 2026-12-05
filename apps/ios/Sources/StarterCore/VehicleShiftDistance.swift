/// Calculates distance from odometer readings, not from location or estimated travel.
public enum VehicleShiftDistance {
    public static func kilometers(start: Int, end: Int?) -> Int? {
        guard let end, start >= 0, end >= start, end <= 9_999_999 else { return nil }
        return end - start
    }
}
