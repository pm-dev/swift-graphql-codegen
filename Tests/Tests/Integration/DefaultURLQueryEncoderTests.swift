import Foundation
import Testing
@testable import Fixtures

struct DefaultURLQueryEncoderTests {
    private struct AnonymousQuery: GraphQLQuery {
        struct Data: Decodable, Sendable {}

        static let operationName: String? = nil
        static let document = "{viewer{id}}"
        static let operationIdentifier = "unused"

        let variables: Never? = nil
        let extensions: [String: Fixtures.AnyEncodable]? = nil
    }

    private struct CurrentUserQuery: GraphQLQuery {
        struct Data: Decodable, Sendable {}

        static let operationName: String? = "CurrentUser"
        static let document = "query CurrentUser{viewer{id}}"
        static let operationIdentifier = "custom-identifier"

        let variables: Never? = nil
        let extensions: [String: Fixtures.AnyEncodable]? = nil
    }

    private struct EncodedExtensions: Decodable {
        let requestID: String
    }

    private struct EncodedVariables: Decodable {
        let includeDetails: Bool
    }

    private struct ParameterizedQuery: GraphQLQuery {
        struct Data: Decodable, Sendable {}

        struct Variables: Encodable, Sendable {
            // periphery:ignore - Used through the synthesized Encodable implementation.
            let includeDetails: Bool
        }

        static let operationName: String? = "Parameterized"
        static let document = "query Parameterized($includeDetails:Boolean!){viewer{id}}"
        static let operationIdentifier = "unused"

        let variables = Variables(includeDetails: true)
        let extensions: [String: Fixtures.AnyEncodable]? = [
            "requestID": Fixtures.AnyEncodable("request-id"),
        ]
    }

    private struct PersistedExtensions: Decodable {
        struct PersistedQuery: Decodable {
            let sha256Hash: String
        }

        let persistedQuery: PersistedQuery
    }

    @Test
    func queryItemsUseFormEncoding() {
        let item = URLEncodedQueryItem(name: "request + id", value: "a+b@example.com ~*")

        #expect(item.percentEncoded == "request+%2B+id=a%2Bb%40example.com+%7E*")
    }

    @Test
    func persistedQueryUsesExplicitIdentifierAndOmitsDocument() throws {
        let queryItems = try DefaultURLQueryEncoder().encode(GraphQLRequestPayload(CurrentUserQuery(), mode: .hashOnly))

        #expect(queryItems.map(\.name) == ["operationName", "extensions"])
        let value = try #require(queryItems.first { $0.name == "extensions" }?.value)
        let extensions = try JSONDecoder().decode(PersistedExtensions.self, from: Data(value.utf8))
        #expect(extensions.persistedQuery.sha256Hash == CurrentUserQuery.operationIdentifier)
    }

    @Test
    func includesDocumentInStandardQuery() throws {
        let queryItems = try DefaultURLQueryEncoder().encode(GraphQLRequestPayload(CurrentUserQuery(), mode: .document))

        #expect(queryItems.map(\.name) == ["operationName", "query"])
        #expect(queryItems.first { $0.name == "query" }?.value == CurrentUserQuery.document)
    }

    @Test
    func omitsAbsentOperationName() throws {
        let queryItems = try DefaultURLQueryEncoder().encode(GraphQLRequestPayload(AnonymousQuery(), mode: .document))

        #expect(queryItems.map(\.name) == ["query"])
    }

    @Test
    func encodesPresentVariablesAndExtensionsAsJSONMaps() throws {
        let queryItems = try DefaultURLQueryEncoder().encode(GraphQLRequestPayload(ParameterizedQuery(), mode: .document))

        #expect(queryItems.map(\.name) == ["operationName", "query", "variables", "extensions"])

        let variablesValue = try #require(queryItems.first { $0.name == "variables" }?.value)
        let variablesData = try #require(variablesValue.data(using: .utf8))
        let variables = try JSONDecoder().decode(EncodedVariables.self, from: variablesData)
        #expect(variables.includeDetails)

        let extensionsValue = try #require(queryItems.first { $0.name == "extensions" }?.value)
        let extensionsData = try #require(extensionsValue.data(using: .utf8))
        let extensions = try JSONDecoder().decode(EncodedExtensions.self, from: extensionsData)
        #expect(extensions.requestID == "request-id")
    }
}
