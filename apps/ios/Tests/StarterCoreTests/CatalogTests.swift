import XCTest
@testable import StarterCore

final class CatalogTests: XCTestCase {
    func testDemoHasStableUniqueIdentifiers() async throws {
        let repo = DemoCatalogRepository()
        let first = try await repo.items()
        let second = try await repo.items()
        XCTAssertFalse(first.isEmpty)
        XCTAssertEqual(first, second)
        XCTAssertEqual(Set(first.map(\.id)).count, first.count)
    }
    func testRejectsInsecureEndpointsAndEmbeddedCredentials() {
        for value in ["http://example.com/items", "https://user:password@example.com/items"] {
            XCTAssertThrowsError(try RemoteCatalogRepository(endpoint: URL(string: value)!))
        }
    }
    func testWireContractDecodes() throws {
        let data = Data(#"[{"id":"1","title":"Item","summary":"Details"}]"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode([CatalogItem].self, from: data).first?.id, "1")
    }
}
