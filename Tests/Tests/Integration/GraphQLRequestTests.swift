import CryptoKit
import Foundation
import GraphQLCodegen
import Testing
@testable import Fixtures

struct GraphQLRequestTests {
    private final class TrackingHTTPBodyEncoder: HTTPBodyEncoder {
        let contentType = "application/json"
        private(set) var initialRequestCount = 0
        private(set) var persistRequestCount = 0

        func encode<Operation: GraphQLOperation>(
            operation: Operation,
            automaticPersistedOperationPhase: AutomaticPersistedOperationPhase?
        ) throws -> Data {
            switch automaticPersistedOperationPhase {
            case .some(.initialRequestWithHash): initialRequestCount += 1
            case .some(.persistRequestWithDocument): persistRequestCount += 1
            case nil: break
            }
            return try JSONBodyEncoder().encode(
                operation: operation,
                automaticPersistedOperationPhase: automaticPersistedOperationPhase
            )
        }
    }

    private final class TrackingURLQueryEncoder: URLQueryEncoder {
        private(set) var encodeCount = 0

        func encode<Operation: GraphQLOperation>(
            operation: Operation,
            automaticPersistedOperationPhase: AutomaticPersistedOperationPhase?
        ) throws -> [URLEncodedQueryItem] {
            encodeCount += 1
            return try DefaultURLQueryEncoder().encode(
                operation: operation,
                automaticPersistedOperationPhase: automaticPersistedOperationPhase
            )
        }
    }

    private struct EncodedExtensions: Decodable {
        struct PersistedQuery: Decodable {
            let sha256Hash: String
            let version: Int
        }

        let persistedQuery: PersistedQuery
    }

    private struct EncodedDocument: Decodable {
        let query: String?
    }

    private struct EncodedRequest: Decodable {
        struct Variables: Decodable {
            let state: String
        }

        let extensions: EncodedExtensions
        let operationName: String?
        let query: String?
        let variables: Variables
    }

    private let endpoint = URL(string: "https://example.com/graphql")!
    private let operation = NodeQuery(state: .stopped)

    @Test
    func manifestMatchesCompiledOperationAndRequest() async throws {
        let definitions = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Fixtures/Definitions/Integration")
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let manifestURL = directory.appending(path: "manifest.json")
        let codegen = Codegen(
            .configuration(
                input: .input(
                    schemaSource: .SDLSchemaFile(definitions.appending(path: "schema.sdl")),
                    documentDirectories: [definitions.appending(path: "Operations")]
                ),
                output: .output(
                    schema: .schema(directory: directory),
                    documents: .documents(directory: .directory(directory)),
                    support: .support(directory: directory)
                )
            )
        )
        try await codegen.generatePersistedOperationManifestFile(at: manifestURL)
        let manifest = try JSONDecoder().decode(PersistedOperationManifest.self, from: Data(contentsOf: manifestURL))
        let entry = try #require(manifest.operations.first { $0.name == NodeQuery.operationName })
        let body = try JSONBodyEncoder().encode(
            operation: operation,
            automaticPersistedOperationPhase: .persistRequestWithDocument
        )
        let encoded = try JSONDecoder().decode(EncodedRequest.self, from: body)
        let query = try #require(encoded.query)
        #expect(entry.body.utf8.elementsEqual(NodeQuery.document.utf8))
        #expect(entry.body.utf8.elementsEqual(query.utf8))
        #expect(entry.id == NodeQuery.operationIdentifier)
        #expect(entry.id == encoded.extensions.persistedQuery.sha256Hash)
        #expect(entry.id == SHA256.hash(data: Data(query.utf8)).map { String(format: "%02x", $0) }.joined())
    }

    @Test
    func convertedEnumCasesPreserveGraphQLWireValues() throws {
        #expect(State.allCases.map(\.rawValue) == ["READY", "IN_PROGRESS", "RUNNING", "STOPPED"])
        let data = Data(#"["READY","FUTURE_STATE"]"#.utf8)
        let decoded = try JSONDecoder().decode([GraphQLEnum<State>].self, from: data)
        #expect(decoded == [.known(.ready), .unknown("FUTURE_STATE")])
        #expect(try JSONEncoder().encode(decoded) == data)
    }

    @Test
    func GETRequestsPercentEncodePlusSignsInQueryParameters() throws {
        let endpoint = try #require(URL(string: "https://example.com/graphql?existing=a+b#section"))
        let operation = NodeQuery(
            state: .stopped,
            extensions: ["email": Fixtures.AnyEncodable("a+b@example.com")]
        )
        let standardRequest = try GraphQLRequest(
            query: operation,
            endpoint: endpoint,
            strategy: .GET()
        )
        let request = try GraphQLRequest(
            query: operation,
            endpoint: endpoint,
            strategy: .GETWithAutomaticPersistedOperations(retryPolicy: .GET())
        )
        let retry = try #require(request.persistedOperationRetry)
        let retriedRequest = try request.updated(for: retry)
        let subscriptionRequest = try GraphQLRequest(
            subscription: StateChangedSubscription(
                extensions: ["email": Fixtures.AnyEncodable("a+b@example.com")]
            ),
            endpoint: endpoint
        )

        for urlRequest in [
            standardRequest.urlRequest,
            request.urlRequest,
            retriedRequest.urlRequest,
            subscriptionRequest.urlRequest,
        ] {
            let url = try #require(urlRequest.url)
            let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
            let query = try #require(components.percentEncodedQuery)
            #expect(query.hasPrefix("existing=a+b&"))
            #expect(query.contains("a%2Bb%40example.com"))
            #expect(components.fragment == "section")
        }
    }

    @Test
    func compiledFixtureSupportsMutationAndSubscriptionRequests() throws {
        let mutationRequest = try GraphQLRequest(
            operation: SetStateMutation(state: .stopped),
            endpoint: endpoint
        )
        #expect(mutationRequest.urlRequest.httpMethod == "POST")
        #expect(mutationRequest.persistedOperationRetry != nil)

        let subscriptionRequest = try GraphQLRequest(
            subscription: StateChangedSubscription(),
            endpoint: endpoint
        )
        #expect(subscriptionRequest.urlRequest.httpMethod == "GET")
        #expect(subscriptionRequest.urlRequest.value(forHTTPHeaderField: "accept") == "text/event-stream")
        #expect(subscriptionRequest.persistedOperationRetry == nil)

        let url = try #require(subscriptionRequest.urlRequest.url)
        let queryItems = try formDecodedQueryItems(from: url)
        #expect(
            queryItems.first { $0.name == "query" }?.value
                == StateChangedSubscription.document
        )

        let postSubscriptionRequest = try GraphQLRequest(
            subscription: StateChangedSubscription(),
            endpoint: endpoint,
            strategy: .POST()
        )
        #expect(postSubscriptionRequest.urlRequest.httpMethod == "POST")
        #expect(postSubscriptionRequest.persistedOperationRetry == nil)
        let body = try JSONDecoder().decode(
            EncodedDocument.self,
            from: #require(postSubscriptionRequest.urlRequest.httpBody)
        )
        #expect(body.query == StateChangedSubscription.document)
    }

    @Test
    func erasedValuesUseTheConfiguredDateStrategy() throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        let value = Date(timeIntervalSince1970: 123)
        let optional: Fixtures.AnyEncodable? = Fixtures.AnyEncodable(Optional(value))
        let erased = try #require(optional)
        #expect(try encoder.encode(erased) == encoder.encode(value))
    }

    @Test(arguments: ["success", "miss", "ordinary"])
    func automaticPersistenceRetriesOnlyOnce(scenario: String) async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PersistedQueryProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let retry = TrackingURLQueryEncoder()
        let request = try GraphQLRequest(
            query: operation,
            endpoint: endpoint.appending(path: scenario),
            strategy: .GETWithAutomaticPersistedOperations(retryPolicy: .GET(queryEncoder: retry))
        )
        do {
            let result = try await session.request(request)
            #expect(result.data?.node.__typename == "Person")
            #expect(scenario == "success")
        } catch let error as GraphQLResponse<NodeQuery.Data>.RequestError {
            #expect(scenario != "success")
            #expect(error.errors.first?.message == (scenario == "ordinary" ? "Denied" : "PersistedQueryNotFound"))
        }
        #expect(retry.encodeCount == (scenario == "ordinary" ? 0 : 1))
    }

    @Test
    func automaticPersistedOperationDefersGETRetryEncoding() throws {
        let retryEncoder = TrackingURLQueryEncoder()
        let request = try GraphQLRequest(
            query: operation,
            endpoint: endpoint,
            strategy: .GETWithAutomaticPersistedOperations(
                retryPolicy: .GET(queryEncoder: retryEncoder)
            )
        )

        #expect(retryEncoder.encodeCount == 0)
        let retry = try #require(request.persistedOperationRetry)
        _ = try request.updated(for: retry)
        #expect(retryEncoder.encodeCount == 1)
    }

    @Test
    func automaticPersistedOperationRetriesWithGET() throws {
        var request = try GraphQLRequest(
            query: operation,
            endpoint: endpoint,
            strategy: .GETWithAutomaticPersistedOperations(retryPolicy: .GET())
        )
        request.urlRequest.setValue("Bearer token", forHTTPHeaderField: "authorization")

        let retry = try #require(request.persistedOperationRetry)
        let updatedRequest = try request.updated(for: retry)
        let urlRequest = updatedRequest.urlRequest

        #expect(updatedRequest.persistedOperationRetry == nil)
        #expect(urlRequest.httpMethod == "GET")
        #expect(urlRequest.httpBody == nil)
        #expect(urlRequest.value(forHTTPHeaderField: "content-type") == nil)
        #expect(urlRequest.value(forHTTPHeaderField: "authorization") == "Bearer token")

        let url = try #require(urlRequest.url)
        let queryItems = try formDecodedQueryItems(from: url)
        #expect(queryItems.first { $0.name == "operationName" }?.value == "Node")
        #expect(queryItems.first { $0.name == "query" }?.value == NodeQuery.document)

        let variablesData = try #require(queryItems.first { $0.name == "variables" }?.value.data(using: .utf8))
        let variables = try JSONDecoder().decode(EncodedRequest.Variables.self, from: variablesData)
        #expect(variables.state == "STOPPED")

        let extensionsData = try #require(queryItems.first { $0.name == "extensions" }?.value.data(using: .utf8))
        let extensions = try JSONDecoder().decode(EncodedExtensions.self, from: extensionsData)
        #expect(extensions.persistedQuery.version == 1)
        #expect(extensions.persistedQuery.sha256Hash.count == 64)
    }

    @Test
    func automaticPersistedOperationDefaultsToPOSTRetry() throws {
        var request = try GraphQLRequest(
            query: operation,
            endpoint: endpoint,
            strategy: .GETWithAutomaticPersistedOperations()
        )
        request.urlRequest.setValue("Bearer token", forHTTPHeaderField: "authorization")

        let retry = try #require(request.persistedOperationRetry)
        let updatedRequest = try request.updated(for: retry)
        let urlRequest = updatedRequest.urlRequest

        #expect(updatedRequest.persistedOperationRetry == nil)
        #expect(urlRequest.url == endpoint)
        #expect(urlRequest.httpMethod == "POST")
        #expect(urlRequest.value(forHTTPHeaderField: "content-type") == "application/json")
        #expect(urlRequest.value(forHTTPHeaderField: "authorization") == "Bearer token")

        let body = try JSONDecoder().decode(EncodedRequest.self, from: #require(urlRequest.httpBody))
        #expect(body.operationName == "Node")
        #expect(body.query == NodeQuery.document)
        #expect(body.variables.state == "STOPPED")
        #expect(body.extensions.persistedQuery.version == 1)
        #expect(body.extensions.persistedQuery.sha256Hash.count == 64)
    }

    @Test
    func automaticPersistedOperationCanStartWithPOSTAndRetryWithGET() throws {
        let request = try GraphQLRequest(
            query: operation,
            endpoint: endpoint,
            strategy: .POSTWithAutomaticPersistedOperations(retryPolicy: .GET())
        )

        #expect(request.urlRequest.httpMethod == "POST")
        let retry = try #require(request.persistedOperationRetry)
        let updatedRequest = try request.updated(for: retry)
        let urlRequest = updatedRequest.urlRequest

        #expect(updatedRequest.persistedOperationRetry == nil)
        #expect(urlRequest.httpMethod == "GET")
        #expect(urlRequest.httpBody == nil)
        let url = try #require(urlRequest.url)
        let queryItems = try formDecodedQueryItems(from: url)
        #expect(queryItems.first { $0.name == "query" }?.value == NodeQuery.document)
    }

    @Test
    func automaticPersistedOperationUsesExplicitPOSTRetryEncoder() throws {
        let initialEncoder = TrackingHTTPBodyEncoder()
        let retryEncoder = TrackingHTTPBodyEncoder()
        let request = try GraphQLRequest(
            query: operation,
            endpoint: endpoint,
            strategy: .POSTWithAutomaticPersistedOperations(
                bodyEncoder: initialEncoder,
                retryPolicy: .POST(bodyEncoder: retryEncoder)
            )
        )

        #expect(initialEncoder.initialRequestCount == 1)
        #expect(initialEncoder.persistRequestCount == 0)
        #expect(retryEncoder.initialRequestCount == 0)
        #expect(retryEncoder.persistRequestCount == 0)

        let retry = try #require(request.persistedOperationRetry)
        _ = try request.updated(for: retry)

        #expect(initialEncoder.persistRequestCount == 0)
        #expect(retryEncoder.persistRequestCount == 1)
    }
}

private func formDecodedQueryItems(from url: URL) throws -> [URLEncodedQueryItem] {
    let query = try #require(url.query(percentEncoded: true))
    return try query.split(separator: "&").map { parameter in
        let components = parameter.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
        let name = try #require(components.first?.replacingOccurrences(of: "+", with: " ").removingPercentEncoding)
        let value = try #require(components.last?.replacingOccurrences(of: "+", with: " ").removingPercentEncoding)
        return URLEncodedQueryItem(name: name, value: value)
    }
}

private final class PersistedQueryProtocol: URLProtocol {
    // swiftlint:disable:next non_overridable_class_declaration static_over_final_class
    override class func canInit(with _: URLRequest) -> Bool { true }
    // swiftlint:disable:next non_overridable_class_declaration static_over_final_class
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url,
              let response = HTTPURLResponse(
                  url: url,
                  statusCode: 200,
                  httpVersion: nil,
                  headerFields: ["Content-Type": "application/json"]
              )
        else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let items = try? formDecodedQueryItems(from: url)
        let hasDocument = items?.contains { $0.name == "query" && $0.value == NodeQuery.document } == true
        let body: String
        if url.lastPathComponent == "ordinary" {
            body = #"{"errors":[{"message":"Denied"}]}"#
        } else if hasDocument && url.lastPathComponent == "success" {
            body = #"{"data":{"node":{"__typename":"Person","id":"1","name":"A","email":"a@example.com"}}}"#
        } else {
            body = #"{"errors":[{"message":"PersistedQueryNotFound"}]}"#
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
