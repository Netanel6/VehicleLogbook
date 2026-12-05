import Foundation
import XCTest
@testable import StarterCore

final class VehicleHistoryWorkbookTests: XCTestCase {
    private func instant(_ value: String) throws -> Date {
        try XCTUnwrap(ISO8601DateFormatter().date(from: value))
    }

    func testHistoricalIsraelTimeUsesOffsetAtEachEvent() throws {
        let winter = try instant("2026-01-15T10:10:13Z")
        let summer = try instant("2026-07-15T10:10:13Z")
        let winterWallClock = try instant("2026-01-15T12:10:13Z")
        let summerWallClock = try instant("2026-07-15T13:10:13Z")
        let expected: (Date) -> Double = { $0.timeIntervalSince1970 / 86_400 + 25_569 }
        XCTAssertEqual(VehicleHistoryWorkbook.excelIsraelTime(winter), expected(winterWallClock), accuracy: 1e-8)
        XCTAssertEqual(VehicleHistoryWorkbook.excelIsraelTime(summer), expected(summerWallClock), accuracy: 1e-8)
        // The fall transition repeats 01:30 on local wall clocks; no duplicate zone column.
        let before = try instant("2026-10-24T22:30:00Z")
        let after = try instant("2026-10-24T23:30:00Z")
        XCTAssertEqual(VehicleHistoryWorkbook.excelIsraelTime(before), VehicleHistoryWorkbook.excelIsraelTime(after),
                       accuracy: 1e-8)
    }

    func testShiftDistanceIncludesZeroAndRejectsMissingOrInvalidOdometer() {
        XCTAssertEqual(VehicleShiftDistance.kilometers(start: 500, end: 542), 42)
        XCTAssertEqual(VehicleShiftDistance.kilometers(start: 500, end: 500), 0)
        XCTAssertNil(VehicleShiftDistance.kilometers(start: 500, end: nil))
        XCTAssertNil(VehicleShiftDistance.kilometers(start: 500, end: 499))
        XCTAssertNil(VehicleShiftDistance.kilometers(start: -1, end: 500))
        XCTAssertNil(VehicleShiftDistance.kilometers(start: 500, end: 10_000_000))
    }

    func testValidatesBoundsAndSheetNames() {
        XCTAssertThrowsError(try VehicleHistoryWorkbook.make(sheetName: "לא/תקין", title: "", summary: "",
                                                              columns: [.init("רכב")], rows: []))
        XCTAssertThrowsError(try VehicleHistoryWorkbook.make(sheetName: "רכב", title: "", summary: "",
                                                              columns: [.init("רכב")], rows: [[.blank, .blank]]))
    }

    #if os(macOS)
    func testWorkbookZipAndXmlAreReadable() throws {
        let shifts: [VehicleHistoryWorkbook.Shift] = [
            .init(plate: "0000107", openedAt: try instant("2026-01-15T10:10:13Z"), closedAt: nil,
                  startKm: 1200, endKm: nil),
            .init(plate: "0000170", openedAt: try instant("2026-07-15T10:10:13Z"),
                  closedAt: try instant("2026-07-15T11:40:20Z"), startKm: 1290, endKm: 1355),
        ]
        let archive = try VehicleHistoryWorkbook.make(shifts)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("history.xlsx")
        try archive.write(to: file, options: .atomic)
        _ = try unzip(["-t", file.path])
        for entry in ["\\[Content_Types\\].xml", "_rels/.rels", "xl/workbook.xml", "xl/_rels/workbook.xml.rels",
                      "xl/styles.xml", "xl/worksheets/sheet1.xml"] {
            let xml = try unzip(["-p", file.path, entry])
            XCTAssertTrue(XMLParser(data: xml).parse(), "Invalid XML in \(entry)")
        }
        let sheet = String(decoding: try unzip(["-p", file.path, "xl/worksheets/sheet1.xml"]), as: UTF8.self)
        XCTAssertTrue(sheet.contains("rightToLeft=\"1\""))
        XCTAssertTrue(sheet.contains("שעות לפי שעון ישראל"))
        XCTAssertTrue(sheet.contains("0000107"))
        XCTAssertTrue(sheet.contains("מרחק משמרת (ק״מ)"))
        XCTAssertTrue(sheet.contains("סך מרחק: 65 ק״מ"))
        XCTAssertTrue(sheet.contains("<c r=\"G4\" s=\"0\"/>"))
        XCTAssertNotNil(sheet.range(of: #"<c r="G5" s="[0-9]+" t="n"><v>65</v>"#, options: .regularExpression))
        XCTAssertTrue(sheet.contains("A3:G5"))
        XCTAssertTrue(sheet.contains("<c r=\"E4\" s=\"0\"/>"))
        XCTAssertTrue(sheet.contains("<c r=\"C5\" s=\"6\" t=\"n\">"))

        let services = try VehicleHistoryWorkbook.make(
            sheetName: "טיפול & בדיקה", title: "טיפול", summary: "נתוני דוגמה",
            columns: [.init("מקום", width: 19), .init("הערה", width: 24), .init("שעה", width: 24)],
            rows: [[.text("מוסך & חלפים"), .text("=4+2\nשורה נוספת לבדיקת גלישה"), .date(shifts[0].openedAt)]]
        )
        try services.write(to: file, options: .atomic)
        let xml = String(decoding: try unzip(["-p", file.path, "xl/worksheets/sheet1.xml"]), as: UTF8.self)
        XCTAssertTrue(xml.contains("מוסך &amp; חלפים"))
        XCTAssertTrue(xml.contains("=4+2"))
        XCTAssertFalse(xml.contains("<f>"))
        XCTAssertTrue(xml.contains("<row r=\"4\" ht=\"") && !xml.contains("<row r=\"4\" ht=\"22\""))
    }

    func testShareStagesAnActualProtectedNamedWorkbookAndOnlyExpiresOlderCopies() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? files.removeItem(at: root) }
        let workbook = try VehicleHistoryWorkbook.make([
            .init(plate: "0000107", openedAt: try instant("2026-01-15T10:10:13Z"),
                  closedAt: nil, startKm: 1234, endKm: nil),
        ])
        let first = try VehicleHistoryWorkbook.stageForSharing(workbook, report: .shifts, root: root, now: Date())
        let second = try VehicleHistoryWorkbook.stageForSharing(workbook, report: .treatments, root: root, now: Date())
        XCTAssertEqual(first.lastPathComponent, "VehicleLogbook-Shifts.xlsx")
        XCTAssertEqual(second.lastPathComponent, "VehicleLogbook-Treatments.xlsx")
        XCTAssertNotEqual(first.deletingLastPathComponent(), second.deletingLastPathComponent())
        XCTAssertEqual(try Data(contentsOf: first), workbook)
        _ = try unzip(["-t", first.path])
        XCTAssertEqual(try files.attributesOfItem(atPath: first.path)[.posixPermissions] as? Int, 0o600)
        XCTAssertEqual(try files.attributesOfItem(atPath: first.deletingLastPathComponent().path)[.posixPermissions]
                       as? Int, 0o700)

        let unrelated = root.appendingPathComponent("unmanaged", isDirectory: true)
        try files.createDirectory(at: unrelated, withIntermediateDirectories: false)
        let future = Date().addingTimeInterval(49 * 60 * 60)
        let third = try VehicleHistoryWorkbook.stageForSharing(workbook, report: .shifts, root: root, now: future)
        XCTAssertFalse(files.fileExists(atPath: first.path))
        XCTAssertFalse(files.fileExists(atPath: second.path))
        XCTAssertTrue(files.fileExists(atPath: unrelated.path))
        XCTAssertEqual(try Data(contentsOf: third), workbook)
    }

    private func unzip(_ arguments: [String]) throws -> Data {
        let command = Process()
        let output = Pipe()
        command.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        command.arguments = arguments
        command.standardOutput = output
        try command.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        command.waitUntilExit()
        XCTAssertEqual(command.terminationStatus, 0, String(decoding: data, as: UTF8.self))
        return data
    }
    #endif
}
