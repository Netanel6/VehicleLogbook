import CoreGraphics
import Foundation

public enum LicensePlate {
    public struct Observation {
        public let text: String
        public let bounds: CGRect

        public init(text: String, bounds: CGRect) {
            self.text = text
            self.bounds = bounds
        }
    }

    /// Preserves the form/backend contract, including leading zeroes.
    public static func normalized(_ input: String) -> String? {
        let digits = input.filter { !$0.isWhitespace && $0 != "-" }
        guard (7...8).contains(digits.utf8.count), isASCIINumber(digits) else { return nil }
        return digits
    }

    /// Accept one unambiguous number. OCR may report digit groups as separate
    /// items; only combine nearby groups on the same row, in left-to-right order.
    public static func suggestion(from observations: [Observation]) -> String? {
        var candidates = Set(observations.compactMap { wholePlate($0.text) })
        // Retain non-numeric items as separators; never stitch across intervening text.
        let items = observations.filter { !$0.bounds.isEmpty }.sorted { $0.bounds.minX < $1.bounds.minX }
        for middle in items {
            let row = items.filter {
                let overlap = min($0.bounds.maxY, middle.bounds.maxY) - max($0.bounds.minY, middle.bounds.minY)
                return overlap >= 0.55 * min($0.bounds.height, middle.bounds.height)
            }
            guard let index = row.firstIndex(where: { $0.bounds == middle.bounds && $0.text == middle.text }),
                  index + 1 < row.count else { continue }
            let next = row[index + 1]
            guard adjacent(middle.bounds, next.bounds) else { continue }
            let pair = middle.text + " " + next.text
            if let plate = wholePlate(pair) { candidates.insert(plate) }
            if index > 0, adjacent(row[index - 1].bounds, middle.bounds),
               let plate = wholePlate(row[index - 1].text + " " + pair) {
                candidates.insert(plate)
            }
        }
        return candidates.count == 1 ? candidates.first : nil
    }

    private static func adjacent(_ lhs: CGRect, _ rhs: CGRect) -> Bool {
        let height = max(lhs.height, rhs.height)
        let gap = rhs.minX - lhs.maxX
        return gap >= -height * 0.15 && gap <= height * 1.15
    }

    private static func cleaned(_ input: String) -> String {
        let directionMarkers = CharacterSet(charactersIn: "\u{200E}\u{200F}\u{061C}\u{202A}\u{202B}\u{202C}\u{2066}\u{2067}\u{2068}\u{2069}")
        return String(input.unicodeScalars.filter { !directionMarkers.contains($0) })
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func wholePlate(_ input: String) -> String? {
        var text = cleaned(input)
        // A country badge may be delivered in the same OCR item as the digits.
        text = text.replacingOccurrences(of: #"(?i)^(?:ISRAEL|ISR|IL|ישראל)\s*(?=[0-9])"#,
                                         with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: #"(?i)(?<=[0-9])\s*(?:ISRAEL|ISR|IL|ישראל)$"#,
                                         with: "", options: .regularExpression)
        if isASCIINumber(text) { return normalized(text) }
        // Live OCR reads a plate's dashes as many marks (dots, colons, bullets, degree signs,
        // Unicode dashes). Treat anything that is not a letter or digit as a group separator;
        // letters and non-ASCII digits still reject the read below.
        text = String(String.UnicodeScalarView(text.unicodeScalars.map {
            $0 != "º" && CharacterSet.alphanumerics.contains($0) ? $0 : "-"
        }))
        let groups = text.split(whereSeparator: { $0.isWhitespace || $0 == "-" }).map(String.init)
        guard groups.allSatisfy(isASCIINumber) else { return nil }
        let sizes = groups.map(\.count)
        return sizes == [2, 3, 2] || sizes == [3, 2, 3] ? groups.joined() : nil
    }

    private static func isASCIINumber(_ value: String) -> Bool {
        !value.isEmpty && value.utf8.allSatisfy { (48...57).contains($0) }
    }
}
