import Foundation

/// Local, dependency-free Excel exports for already-authorized vehicle history.
public enum VehicleHistoryWorkbook {
    public struct Shift: Sendable {
        let plate: String
        let openedAt: Date
        let closedAt: Date?
        let startKm: Int
        let endKm: Int?

        public init(plate: String, openedAt: Date, closedAt: Date?, startKm: Int, endKm: Int?) {
            self.plate = plate
            self.openedAt = openedAt
            self.closedAt = closedAt
            self.startKm = startKm
            self.endKm = endKm
        }
    }

    public struct Column: Sendable {
        let title: String
        let width: Int

        public init(_ title: String, width: Int = 19) {
            self.title = title
            self.width = width
        }
    }

    public enum Cell: Sendable {
        case text(String), number(Int), date(Date), blank
    }

    public static func make(_ shifts: [Shift]) throws -> Data {
        let distances = shifts.map { shift in
            shift.closedAt == nil ? nil : VehicleShiftDistance.kilometers(start: shift.startKm, end: shift.endKm)
        }
        let recorded = distances.compactMap { $0 }
        let total = recorded.isEmpty ? "" : "  |  סך מרחק: \(recorded.reduce(0, +).formatted()) ק״מ"
        return try make(
            sheetName: "היסטוריית משמרות",
            title: "היסטוריית המשמרות שלי",
            summary: "ספר רכב  |  \(shifts.count) משמרות  |  שעות לפי שעון ישראל\(total)",
            columns: [Column("לוחית רישוי", width: 17), Column("סטטוס", width: 17),
                      Column("שעת פתיחה", width: 25), Column("ק״מ בפתיחה", width: 17),
                      Column("שעת סגירה", width: 25), Column("ק״מ בסגירה", width: 17),
                      Column("מרחק משמרת (ק״מ)", width: 24)],
            rows: zip(shifts, distances).map { shift, distance in
                [.text(shift.plate), .text(shift.closedAt == nil ? "פעילה" : "סגורה"),
                 .date(shift.openedAt), .number(shift.startKm), shift.closedAt.map(Cell.date) ?? .blank,
                 shift.endKm.map(Cell.number) ?? .blank, distance.map(Cell.number) ?? .blank]
            }
        )
    }

    public static func make(sheetName: String, title: String, summary: String,
                            columns: [Column], rows: [[Cell]]) throws -> Data {
        guard (1...26).contains(columns.count), rows.count <= 1_048_573,
              rows.allSatisfy({ $0.count == columns.count }),
              (1...31).contains(sheetName.utf16.count),
              sheetName.rangeOfCharacter(from: CharacterSet(charactersIn: "[]:*?/\\'")) == nil else {
            throw CocoaError(.fileWriteUnknown)
        }
        return try archive([
            ("[Content_Types].xml", contentTypes),
            ("_rels/.rels", packageRelationships),
            ("xl/workbook.xml", workbook(sheetName)),
            ("xl/_rels/workbook.xml.rels", workbookRelationships),
            ("xl/styles.xml", styles),
            ("xl/worksheets/sheet1.xml", worksheet(title: title, summary: summary, columns: columns, values: rows)),
        ])
    }

    public enum ShareReport: Sendable {
        case shifts, treatments

        var fileName: String {
            switch self {
            case .shifts: "VehicleLogbook-Shifts.xlsx"
            case .treatments: "VehicleLogbook-Treatments.xlsx"
            }
        }
    }

    /// Stage an actual file for share extensions that cannot consume raw Data.
    /// Private, uniquely named directories permit repeated and overlapping shares
    /// without replacing an earlier file still being read by an extension.
    public static func stageForSharing(_ workbook: Data, report: ShareReport) throws -> URL {
        try stageForSharing(
            workbook, report: report,
            root: FileManager.default.temporaryDirectory.appendingPathComponent("VehicleLogbook-XLSX-Shares",
                                                                               isDirectory: true),
            now: Date()
        )
    }

    static func stageForSharing(_ workbook: Data, report: ShareReport, root: URL, now: Date) throws -> URL {
        let files = FileManager.default
        try files.createDirectory(at: root, withIntermediateDirectories: true,
                                  attributes: [.posixPermissions: 0o700])
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .creationDateKey]
        let expiry = now.addingTimeInterval(-48 * 60 * 60)
        if let directories = try? files.contentsOfDirectory(at: root, includingPropertiesForKeys: Array(keys)) {
            for directory in directories where UUID(uuidString: directory.lastPathComponent) != nil {
                guard let values = try? directory.resourceValues(forKeys: keys),
                      values.isDirectory == true, values.isSymbolicLink != true,
                      let created = values.creationDate, created < expiry else { continue }
                // The system receives a copy, but don't delete our recent source
                // merely because ShareLink closed; extensions may still be loading.
                try? files.removeItem(at: directory)
            }
        }

        let directory = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: directory, withIntermediateDirectories: false,
                                  attributes: [.posixPermissions: 0o700])
        let url = directory.appendingPathComponent(report.fileName, isDirectory: false)
        do {
            #if os(iOS)
            try workbook.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            #else
            try workbook.write(to: url, options: .atomic)
            #endif
            try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            return url
        } catch {
            // This path only removes a newly created, unpublished source.
            try? files.removeItem(at: directory)
            throw error
        }
    }

    static func excelIsraelTime(_ date: Date) -> Double {
        // Excel stores wall-clock dates without a zone. Apply Israel's offset at
        // this event, rather than the offset on the day of export.
        let israel = TimeZone(identifier: "Asia/Jerusalem")!
        return (date.timeIntervalSince1970 + Double(israel.secondsFromGMT(for: date))) / 86_400 + 25_569
    }

    private static let spreadsheetNS = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
    private static let relationshipNS = "http://schemas.openxmlformats.org/package/2006/relationships"
    private static let officeRelationshipNS = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"

    private static let contentTypes = """
    <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
      <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
      <Default Extension="xml" ContentType="application/xml"/>
      <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
      <Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
      <Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>
    </Types>
    """

    private static let packageRelationships = """
    <Relationships xmlns="\(relationshipNS)">
      <Relationship Id="rId1" Type="\(officeRelationshipNS)/officeDocument" Target="xl/workbook.xml"/>
    </Relationships>
    """

    private static func workbook(_ sheetName: String) -> String {
    """
    <workbook xmlns="\(spreadsheetNS)" xmlns:r="\(officeRelationshipNS)">
      <sheets><sheet name="\(xml(sheetName))" sheetId="1" r:id="rId1"/></sheets>
    </workbook>
    """
    }

    private static let workbookRelationships = """
    <Relationships xmlns="\(relationshipNS)">
      <Relationship Id="rId1" Type="\(officeRelationshipNS)/worksheet" Target="worksheets/sheet1.xml"/>
      <Relationship Id="rId2" Type="\(officeRelationshipNS)/styles" Target="styles.xml"/>
    </Relationships>
    """

    private static let styles = """
    <styleSheet xmlns="\(spreadsheetNS)">
      <numFmts count="1"><numFmt numFmtId="164" formatCode="dd/mm/yyyy hh:mm:ss"/></numFmts>
      <fonts count="4">
        <font><sz val="11"/><color rgb="FF193247"/><name val="Arial"/></font>
        <font><b/><sz val="20"/><color rgb="FFFFFFFF"/><name val="Arial"/></font>
        <font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Arial"/></font>
        <font><sz val="11"/><color rgb="FF426171"/><name val="Arial"/></font>
      </fonts>
      <fills count="5">
        <fill><patternFill patternType="none"/></fill>
        <fill><patternFill patternType="gray125"/></fill>
        <fill><patternFill patternType="solid"><fgColor rgb="FF13293D"/><bgColor indexed="64"/></patternFill></fill>
        <fill><patternFill patternType="solid"><fgColor rgb="FF17655D"/><bgColor indexed="64"/></patternFill></fill>
        <fill><patternFill patternType="solid"><fgColor rgb="FFF0F7F7"/><bgColor indexed="64"/></patternFill></fill>
      </fills>
      <borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>
      <cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>
      <cellXfs count="11">
        <xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
        <xf numFmtId="0" fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1" applyAlignment="1"><alignment horizontal="right" vertical="center" indent="1"/></xf>
        <xf numFmtId="0" fontId="3" fillId="4" borderId="0" xfId="0" applyFont="1" applyFill="1" applyAlignment="1"><alignment horizontal="right" vertical="center" indent="1"/></xf>
        <xf numFmtId="0" fontId="2" fillId="3" borderId="0" xfId="0" applyFont="1" applyFill="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
        <xf numFmtId="0" fontId="0" fillId="4" borderId="0" xfId="0" applyFill="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
        <xf numFmtId="164" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
        <xf numFmtId="164" fontId="0" fillId="4" borderId="0" xfId="0" applyNumberFormat="1" applyFill="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
        <xf numFmtId="3" fontId="0" fillId="4" borderId="0" xfId="0" applyNumberFormat="1" applyFill="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
        <xf numFmtId="3" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
        <xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0" applyAlignment="1"><alignment horizontal="right" vertical="center" wrapText="1"/></xf>
        <xf numFmtId="0" fontId="0" fillId="4" borderId="0" xfId="0" applyFill="1" applyAlignment="1"><alignment horizontal="right" vertical="center" wrapText="1"/></xf>
      </cellXfs>
      <cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>
    </styleSheet>
    """

    private static func worksheet(title: String, summary: String, columns: [Column], values: [[Cell]]) -> String {
        let addresses = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ".prefix(columns.count))
        let last = addresses[columns.count - 1]
        let header = zip(addresses, columns).map { text("\($0.0)3", $0.1.title, 3) }.joined()
        let widths = columns.enumerated().map { index, column in
            "<col min=\"\(index + 1)\" max=\"\(index + 1)\" width=\"\(min(255, max(8, column.width)))\" customWidth=\"1\"/>"
        }.joined()
        var rows = """
        <row r="1" ht="36" customHeight="1">\(text("A1", title, 1))</row>
        <row r="2" ht="24" customHeight="1">\(text("A2", summary, 2))</row>
        <row r="3" ht="27" customHeight="1">\(header)</row>
        """
        for (index, row) in values.enumerated() {
            let n = index + 4
            let alternate = !index.isMultiple(of: 2)
            let ordinary = alternate ? 4 : 0
            let date = alternate ? 6 : 5
            let mileage = alternate ? 7 : 8
            var lines = 1
            let fields = zip(addresses, row.enumerated()).map { column, pair in
                let (i, field) = pair
                let ref = "\(column)\(n)"
                switch field {
                case .text(let value):
                    let width = max(8, columns[i].width - 2)
                    let count = value.components(separatedBy: .newlines).reduce(0) {
                        $0 + max(1, ($1.count + width - 1) / width)
                    }
                    lines = max(lines, count)
                    return text(ref, value, count > 1 ? (alternate ? 10 : 9) : ordinary)
                case .number(let value): return number(ref, value, mileage)
                case .date(let value): return number(ref, excelIsraelTime(value), date)
                case .blank: return empty(ref, ordinary)
                }
            }
            let height = min(408, max(22, lines * 16))
            rows += "<row r=\"\(n)\" ht=\"\(height)\" customHeight=\"1\">\(fields.joined())</row>"
        }
        let merged = columns.count > 1
            ? "<mergeCells count=\"2\"><mergeCell ref=\"A1:\(last)1\"/><mergeCell ref=\"A2:\(last)2\"/></mergeCells>"
            : ""
        return """
        <worksheet xmlns="\(spreadsheetNS)">
          <sheetViews><sheetView showGridLines="0" rightToLeft="1" workbookViewId="0">
            <pane ySplit="3" topLeftCell="A4" activePane="bottomLeft" state="frozen"/>
            <selection pane="bottomLeft" activeCell="A4" sqref="A4"/>
          </sheetView></sheetViews>
          <sheetFormatPr defaultRowHeight="22"/>
          <cols>\(widths)</cols>
          <sheetData>\(rows)</sheetData>
          <autoFilter ref="A3:\(last)\(values.count + 3)"/>
          \(merged)
        </worksheet>
        """
    }

    private static func text(_ cell: String, _ value: String, _ style: Int) -> String {
        // Inline strings preserve leading zeroes and are not interpreted as formulas.
        return "<c r=\"\(cell)\" s=\"\(style)\" t=\"inlineStr\"><is><t xml:space=\"preserve\">\(xml(value))</t></is></c>"
    }

    private static func xml(_ value: String) -> String {
        value.unicodeScalars.filter {
            $0.value == 9 || $0.value == 10 || $0.value == 13
                || (0x20...0xD7FF).contains($0.value)
                || (0xE000...0xFFFD).contains($0.value)
                || (0x10000...0x10FFFF).contains($0.value)
        }.map { scalar -> String in
            switch scalar.value {
            case 38: "&amp;"
            case 60: "&lt;"
            case 62: "&gt;"
            case 34: "&quot;"
            default: String(scalar)
            }
        }.joined()

    }

    private static func number<T>(_ cell: String, _ value: T, _ style: Int) -> String {
        "<c r=\"\(cell)\" s=\"\(style)\" t=\"n\"><v>\(value)</v></c>"
    }

    private static func empty(_ cell: String, _ style: Int) -> String {
        "<c r=\"\(cell)\" s=\"\(style)\"/>"
    }

    private static let crcTable: [UInt32] = (0..<256).map { value in
        (0..<8).reduce(UInt32(value)) { acc, _ in
            (acc >> 1) ^ (acc & 1 == 1 ? 0xEDB88320 : 0)
        }
    }

    private static func archive(_ sources: [(String, String)]) throws -> Data {
        // OOXML is a ZIP container. Store the six small XML entries directly;
        // this needs no executable, network library, or third-party compression.
        var zip = Data()
        var index = Data()
        let dosDate: UInt16 = 33 // January 1, 1980; deterministic ZIP metadata.
        for (name, content) in sources {
            let path = Data(name.utf8)
            let payload = Data(content.utf8)
            guard let size = UInt32(exactly: payload.count), let offset = UInt32(exactly: zip.count) else {
                throw CocoaError(.fileWriteOutOfSpace)
            }
            let checksum = payload.reduce(UInt32.max) { crc, byte in
                crcTable[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
            } ^ UInt32.max

            zip.le(UInt32(0x04034B50))
            zip.le(UInt16(20)); zip.le(UInt16(0)); zip.le(UInt16(0)) // ZIP version, flags, storage.
            zip.le(UInt16(0)); zip.le(dosDate); zip.le(checksum); zip.le(size); zip.le(size)
            zip.le(UInt16(path.count)); zip.le(UInt16(0)); zip.append(path); zip.append(payload)

            index.le(UInt32(0x02014B50)); index.le(UInt16(20)); index.le(UInt16(20))
            index.le(UInt16(0)); index.le(UInt16(0)); index.le(UInt16(0)); index.le(dosDate)
            index.le(checksum); index.le(size); index.le(size); index.le(UInt16(path.count))
            index.le(UInt16(0)); index.le(UInt16(0)); index.le(UInt16(0)); index.le(UInt16(0))
            index.le(UInt32(0)); index.le(offset); index.append(path)
        }
        guard let indexOffset = UInt32(exactly: zip.count), let indexSize = UInt32(exactly: index.count) else {
            throw CocoaError(.fileWriteOutOfSpace)
        }
        zip.append(index)
        zip.le(UInt32(0x06054B50)); zip.le(UInt16(0)); zip.le(UInt16(0))
        zip.le(UInt16(sources.count)); zip.le(UInt16(sources.count))
        zip.le(indexSize); zip.le(indexOffset); zip.le(UInt16(0))
        return zip
    }
}

private extension Data {
    mutating func le<T: FixedWidthInteger>(_ value: T) {
        var littleEndian = value.littleEndian
        Swift.withUnsafeBytes(of: &littleEndian) { append(contentsOf: $0) }
    }
}
