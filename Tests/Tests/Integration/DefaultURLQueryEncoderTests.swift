import Foundation
import Testing
@testable import Fixtures

struct DefaultURLQueryEncoderTests {
    private struct AnonymousQuery: GraphQLQuery {
        struct Data: Decodable, Sendable {}

        static let operationName: String? = nil
        static let document = "{viewer{id}}"
        static let operationIdentifier = "custom-identifier"

        let variables: Never? = nil
        let extensions: [String: Fixtures.AnyEncodable]? = nil
    }

    private struct PersistedExtensions: Decodable {
        struct PersistedQuery: Decodable {
            let sha256Hash: String
        }

        let persistedQuery: PersistedQuery
    }

    @Test
    func persistedQueryUsesExplicitIdentifierAndOmitsDocument() throws {
        let queryItems = try DefaultURLQueryEncoder().encode(GraphQLRequestPayload(AnonymousQuery(), mode: .hashOnly))

        #expect(!queryItems.contains { $0.name == "query" })
        let value = try #require(queryItems.first { $0.name == "extensions" }?.value)
        let extensions = try JSONDecoder().decode(PersistedExtensions.self, from: Data(value.utf8))
        #expect(extensions.persistedQuery.sha256Hash == AnonymousQuery.operationIdentifier)
    }

    @Test
    func omitsAbsentOperationName() throws {
        let queryItems = try DefaultURLQueryEncoder().encode(GraphQLRequestPayload(AnonymousQuery(), mode: .document))

        #expect(queryItems.map(\.name) == ["query"])
    }
}
