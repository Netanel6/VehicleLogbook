import Foundation

public struct CatalogItem: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let summary: String
    public init(id: String, title: String, summary: String) {
        self.id = id; self.title = title; self.summary = summary
    }
}

public protocol CatalogRepository: Sendable {
    func items() async throws -> [CatalogItem]
}

public struct DemoCatalogRepository: CatalogRepository {
    public init() {}
    public func items() async throws -> [CatalogItem] {
        [CatalogItem(id: "1", title: "Notebook", summary: "An offline sample item."),
         CatalogItem(id: "2", title: "Camera", summary: "Replace this feature with your product.")]
    }
}

public enum APIError: Error { case insecureURL, invalidResponse, status(Int) }

public struct RemoteCatalogRepository: CatalogRepository {
    private let endpoint: URL
    private let session: URLSession
    public init(endpoint: URL, session: URLSession = .shared) throws {
        guard endpoint.scheme == "https", endpoint.host != nil,
              endpoint.user == nil, endpoint.password == nil else { throw APIError.insecureURL }
        self.endpoint = endpoint; self.session = session
    }
    public func items() async throws -> [CatalogItem] {
        var request = URLRequest(url: endpoint)
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw APIError.invalidResponse }
        guard (200..<300).contains(response.statusCode) else { throw APIError.status(response.statusCode) }
        return try JSONDecoder().decode([CatalogItem].self, from: data)
    }
}
