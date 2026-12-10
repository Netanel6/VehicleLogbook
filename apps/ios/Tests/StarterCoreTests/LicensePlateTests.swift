import CoreGraphics
import Foundation
import XCTest
@testable import StarterCore

final class LicensePlateTests: XCTestCase {
    func testManualInputMatchesExistingContract() {
        XCTAssertEqual(LicensePlate.normalized(" 00-123-45 "), "0012345")
        XCTAssertEqual(LicensePlate.normalized("000 12 345"), "00012345")
        for invalid in ["", "123456", "123456789", "AB1234567", "١٢٣٤٥٦٧", "１２３４５６７"] {
            XCTAssertNil(LicensePlate.normalized(invalid))
        }
    }

    func testLiveScanReturnsDigitsOnlyAndKeepsLeadingZeroes() {
        XCTAssertEqual(LicensePlate.suggestion(from: [observation("IL 00–123–45")]), "0012345")
        XCTAssertEqual(LicensePlate.suggestion(from: [observation("000 12 345 ישראל")]), "00012345")
        XCTAssertEqual(LicensePlate.suggestion(from: [observation("00-123-45"), observation("0012345")]), "0012345")
    }

    func testLiveScanAcceptsSeparatorsMisreadByOCR() {
        // Transcripts captured on device from a 55-824-30 plate.
        for text in ["55:824•30", "55:824:30", "55.824°30", "55.824•30", "55:824°30"] {
            XCTAssertEqual(LicensePlate.suggestion(from: [observation(text)]), "5582430", text)
        }
        XCTAssertEqual(LicensePlate.suggestion(from: [observation("123·45—678")]), "12345678")
        // Look-alike marks OCR may return instead of ASCII punctuation.
        for text in ["55∶824∶30", "55：824：30", "55․824˚30", "55⋅824・30", "55 - 824 - 30", "55/824/30", "55º824º30"] {
            XCTAssertEqual(LicensePlate.suggestion(from: [observation(text)]), "5582430", text)
        }
        // A dropped or misread digit or letter must not become a plate.
        for text in ["55.82°30", "nG.570.CC", "12:30", "10.12.2026"] {
            XCTAssertNil(LicensePlate.suggestion(from: [observation(text)]), text)
        }
    }

    func testLiveScanPairsNearbyGroupsInImageOrder() {
        XCTAssertNil(LicensePlate.suggestion(from: [
            observation("67", x: 68), observation("123-45", x: 4, width: 50),
        ])) // wrong grouping must not become a plate
        XCTAssertEqual(LicensePlate.suggestion(from: [
            observation("67", x: 75), observation("12-345", x: 5, width: 55),
        ]), "1234567")
        XCTAssertEqual(LicensePlate.suggestion(from: [
            observation("678", x: 87), observation("45", x: 49), observation("123", x: 10),
        ]), "12345678")
    }

    func testLiveScanDoesNotCombineDifferentRowsOrDistantText() {
        XCTAssertNil(LicensePlate.suggestion(from: [
            observation("12", x: 5), observation("345", x: 42, y: 42), observation("67", x: 81),
        ]))
        XCTAssertNil(LicensePlate.suggestion(from: [
            observation("12", x: 5), observation("345", x: 120), observation("67", x: 155),
        ]))
    }

    func testLiveScanDoesNotGuessFromMixedTextOrCompetingNumbers() {
        for texts in [[], ["ID: 12345678"], ["2026-12-10"], ["123456789"], ["1234567", "7654321"]] {
            XCTAssertNil(LicensePlate.suggestion(from: texts.map { observation($0) }))
        }
    }

    private func observation(_ text: String, x: CGFloat = 0, y: CGFloat = 0,
                             width: CGFloat = 26) -> LicensePlate.Observation {
        .init(text: text, bounds: CGRect(x: x, y: y, width: width, height: 24))
    }
}
