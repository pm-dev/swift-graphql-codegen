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

        func encode(_ payload: GraphQLRequestPayload) throws -> Data {
            if payload.query == nil {
                initialRequestCount += 1
            } else {
                persistRequestCount += 1
            }
            return try JSONBodyEncoder().encode(payload)
        }
    }

    private final class TrackingURLQueryEncoder: URLQueryEncoder {
        private(set) var encodeCount = 0

        func encode(_ payload: GraphQLRequestPayload) throws -> [URLEncodedQueryItem] {
            encodeCount += 1
            return try DefaultURLQueryEncoder().encode(payload)
        }
    }

    private struct EncodedExtensions: Decodable {
        struct PersistedQuery: Decodable {
            let sha256Hash: String
            let version: Int
        }

        let persistedQuery: PersistedQuery
        let timestamp: Int?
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
                    documentDirectories: [definitions.appending(path: "Operations")],
                ),
                output: .output(
                    schema: .schema(directory: directory),
                    documents: .documents(directory: .directory(directory)),
                    support: .support(directory: directory),
                ),
            ),
        )
        try await codegen.generatePersistedOperationManifestFile(at: manifestURL)
        let manifestData = try Data(contentsOf: manifestURL)
        let manifest = try JSONDecoder().decode(PersistedOperationManifest.self, from: manifestData)
        let entry = try #require(manifest.operations.first { $0.name == NodeQuery.operationName })
        let payload = GraphQLRequestPayload(operation, mode: .hashAndDocument)
        let body = try JSONBodyEncoder().encode(payload)
        let encoded = try JSONDecoder().decode(EncodedRequest.self, from: body)
        let query = try #require(encoded.query)
        #expect(entry.body.utf8.elementsEqual(NodeQuery.document.utf8))
        #expect(entry.body.utf8.elementsEqual(query.utf8))
        #expect(entry.id == NodeQuery.operationIdentifier)
        #expect(entry.id == encoded.extensions.persistedQuery.sha256Hash)
        let digest = SHA256.hash(data: Data(query.utf8))
        let expectedID = digest.map { String(format: "%02x", $0) }.joined()
        #expect(entry.id == expectedID)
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
    func GETRequestsPreserveQueryParametersAndExtensions() throws {
        struct Extensions: Decodable {
            let email: String
        }

        let endpoint = try #require(URL(string: "https://example.com/graphql?existing=a+b#section"))
        let operation = NodeQuery(
            state: .stopped,
            extensions: ["email": Fixtures.AnyEncodable("a+b@example.com")],
        )
        let standardRequest = try GraphQLRequest(
            query: operation,
            endpoint: endpoint,
            automaticPersistedOperations: .disabled,
        )
        let standardURL = try #require(standardRequest.urlRequest.url)
        let standardItems = try formDecodedQueryItems(from: standardURL)
        #expect(standardItems.first { $0.name == "query" }?.value == NodeQuery.document)
        let value = try #require(standardItems.first { $0.name == "variables" }?.value)
        let variables = try JSONDecoder().decode(EncodedRequest.Variables.self, from: Data(value.utf8))
        #expect(variables.state == "STOPPED")

        let request = try GraphQLRequest(
            query: operation,
            endpoint: endpoint,
            automaticPersistedOperations: .enabled(retryWith: .get()),
        )
        let retriedRequest = try #require(try request.persistedOperationRetry())
        let subscriptionRequest = try GraphQLRequest(
            subscription: StateChangedSubscription(
                extensions: ["email": Fixtures.AnyEncodable("a+b@example.com")],
            ),
            endpoint: endpoint,
        )

        for urlRequest in [
            standardRequest.urlRequest,
            request.urlRequest,
            retriedRequest,
            subscriptionRequest.urlRequest,
        ] {
            let url = try #require(urlRequest.url)
            let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
            let query = try #require(components.percentEncodedQuery)
            #expect(query.hasPrefix("existing=a+b&"))
            let items = try formDecodedQueryItems(from: url)
            let extensions = try #require(items.first { $0.name == "extensions" }?.value)
            let fields = try JSONDecoder().decode(Extensions.self, from: Data(extensions.utf8))
            #expect(fields.email == "a+b@example.com")
            #expect(components.fragment == "section")
        }
    }

    @Test
    func compiledFixtureSupportsMutationAndSubscriptionRequests() throws {
        let mutationRequest = try GraphQLRequest(
            operation: SetStateMutation(state: .stopped),
            endpoint: endpoint,
        )
        #expect(mutationRequest.urlRequest.httpMethod == "POST")
        #expect(try mutationRequest.persistedOperationRetry() != nil)

        let subscriptionRequest = try GraphQLRequest(
            subscription: StateChangedSubscription(),
            endpoint: endpoint,
        )
        #expect(subscriptionRequest.urlRequest.httpMethod == "GET")
        #expect(subscriptionRequest.urlRequest.value(forHTTPHeaderField: "accept") == "text/event-stream")

        let url = try #require(subscriptionRequest.urlRequest.url)
        let queryItems = try formDecodedQueryItems(from: url)
        #expect(
            queryItems.first { $0.name == "query" }?.value
                == StateChangedSubscription.document,
        )

        let postSubscriptionRequest = try GraphQLRequest(
            subscription: StateChangedSubscription(),
            endpoint: endpoint,
            method: .post(),
        )
        #expect(postSubscriptionRequest.urlRequest.httpMethod == "POST")
        let body = try JSONDecoder().decode(
            EncodedDocument.self,
            from: #require(postSubscriptionRequest.urlRequest.httpBody),
        )
        #expect(body.query == StateChangedSubscription.document)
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
            automaticPersistedOperations: .enabled(retryWith: .get(retry)),
        )
        do {
            let result = try await session.request(request)
            #expect(result.data?.node.__typename == "Person")
            #expect(scenario == "success")
        } catch let error as GraphQLResponse<NodeQuery.Data>.RequestError {
            #expect(scenario != "success")
            let expectedMessage = scenario == "ordinary" ? "Denied" : "PersistedQueryNotFound"
            #expect(error.errors.first?.message == expectedMessage)
        }
        #expect(retry.encodeCount == (scenario == "ordinary" ? 0 : 1))
    }

    @Test(arguments: [false, true])
    func automaticPersistedOperationRetriesWithGET(startWithGET: Bool) throws {
        let request = try GraphQLRequest(
            query: operation,
            endpoint: endpoint,
            method: startWithGET ? .get() : .post(),
            automaticPersistedOperations: .enabled(retryWith: .get()),
        ) {
            $0.url = endpoint.appending(queryItems: [URLQueryItem(name: "tenant", value: "b")])
            $0.setValue("Bearer token", forHTTPHeaderField: "authorization")
        }
        #expect(request.urlRequest.httpMethod == (startWithGET ? "GET" : "POST"))

        let urlRequest = try #require(try request.persistedOperationRetry())
        #expect(urlRequest.httpMethod == "GET")
        #expect(urlRequest.httpBody == nil)
        #expect(urlRequest.value(forHTTPHeaderField: "content-type") == nil)
        #expect(urlRequest.value(forHTTPHeaderField: "authorization") == "Bearer token")

        let url = try #require(urlRequest.url)
        let queryItems = try formDecodedQueryItems(from: url)
        #expect(queryItems.filter { $0.name == "tenant" }.map(\.value) == ["b"])
        #expect(queryItems.count { $0.name == "extensions" } == 1)
        #expect(queryItems.first { $0.name == "operationName" }?.value == "Node")
        #expect(queryItems.first { $0.name == "query" }?.value == NodeQuery.document)

        let variablesJSON = try #require(queryItems.first { $0.name == "variables" }?.value)
        let variables = try JSONDecoder().decode(EncodedRequest.Variables.self, from: Data(variablesJSON.utf8))
        #expect(variables.state == "STOPPED")

        let extensionsJSON = try #require(queryItems.first { $0.name == "extensions" }?.value)
        let extensions = try JSONDecoder().decode(EncodedExtensions.self, from: Data(extensionsJSON.utf8))
        #expect(extensions.persistedQuery.version == 1)
        #expect(extensions.persistedQuery.sha256Hash == NodeQuery.operationIdentifier)
    }

    @Test
    func automaticPersistedOperationDefaultsToPOSTRetry() throws {
        let destination = try #require(URL(string: "https://tenant.example.com/api?region=a%2Bb"))
        var configurations = 0
        let request = try GraphQLRequest(query: operation, endpoint: endpoint) {
            configurations += 1
            $0.url = destination
            $0.setValue("application/json", forHTTPHeaderField: "Accept")
            $0.setValue("Bearer token", forHTTPHeaderField: "authorization")
        }

        let urlRequest = try #require(try request.persistedOperationRetry())
        #expect(configurations == 1)
        #expect(request.urlRequest.value(forHTTPHeaderField: "Accept") == "application/json")
        #expect(urlRequest.value(forHTTPHeaderField: "Accept") == "application/json")
        let initialURL = try #require(request.urlRequest.url)
        #expect(initialURL.absoluteString.hasPrefix(destination.absoluteString + "&"))
        #expect(urlRequest.url == destination)
        #expect(urlRequest.httpMethod == "POST")
        #expect(urlRequest.value(forHTTPHeaderField: "content-type") == "application/json")
        #expect(urlRequest.value(forHTTPHeaderField: "authorization") == "Bearer token")

        let bodyData = try #require(urlRequest.httpBody)
        let body = try JSONDecoder().decode(EncodedRequest.self, from: bodyData)
        #expect(body.operationName == "Node")
        #expect(body.query == NodeQuery.document)
        #expect(body.variables.state == "STOPPED")
        #expect(body.extensions.persistedQuery.version == 1)
        #expect(body.extensions.persistedQuery.sha256Hash == NodeQuery.operationIdentifier)
    }

    @Test
    func mutationRetriesAtConfiguredDestination() throws {
        let destination = endpoint.appending(path: "tenant")
        let request = try GraphQLRequest(operation: SetStateMutation(state: .stopped), endpoint: endpoint) {
            $0.url = destination
            $0.timeoutInterval = 12
        }
        let retry = try #require(try request.persistedOperationRetry())
        for attempt in [request.urlRequest, retry] {
            #expect(attempt.url == destination)
            #expect(attempt.timeoutInterval == 12)
            #expect(attempt.value(forHTTPHeaderField: "Accept") == "application/graphql-response+json, application/json;q=0.9")
        }
    }

    @Test
    func automaticPersistenceReusesCustomGETEncoderByDefault() throws {
        let encoder = TrackingURLQueryEncoder()
        let request = try GraphQLRequest(query: operation, endpoint: endpoint, method: .get(encoder))
        let retry = try #require(try request.persistedOperationRetry())
        #expect(retry.httpMethod == "GET")
        #expect(encoder.encodeCount == 2)
    }

    @Test(arguments: [false, true])
    func automaticPersistencePreservesJSONEncodingOnPOSTRetry(startWithGET: Bool) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let timestamp = Date(timeIntervalSince1970: 123)
        let query = NodeQuery(state: .stopped, extensions: ["timestamp": Fixtures.AnyEncodable(timestamp)])
        let request = try GraphQLRequest(
            query: query,
            endpoint: endpoint,
            method: startWithGET ? .get(DefaultURLQueryEncoder(jsonEncoder: encoder)) :
                .post(JSONBodyEncoder(jsonEncoder: encoder)),
        )
        if !startWithGET {
            let data = try #require(request.urlRequest.httpBody)
            let fields = try JSONDecoder().decode([String: Fixtures.JSONValue].self, from: data)
            #expect(fields.keys.sorted() == ["extensions", "operationName", "variables"])
        }

        let retry = try #require(try request.persistedOperationRetry())
        #expect(retry.httpMethod == "POST")
        let bodyData = try #require(retry.httpBody)
        let body = try JSONDecoder().decode(EncodedRequest.self, from: bodyData)
        #expect(body.operationName == NodeQuery.operationName)
        #expect(body.extensions.timestamp == 123)
    }

    @Test
    func automaticPersistedOperationUsesExplicitPOSTRetryEncoder() throws {
        let initialEncoder = TrackingHTTPBodyEncoder()
        let retryEncoder = TrackingHTTPBodyEncoder()
        let request = try GraphQLRequest(
            query: operation,
            endpoint: endpoint,
            method: .post(initialEncoder),
            automaticPersistedOperations: .enabled(retryWith: .post(retryEncoder)),
        )

        #expect(initialEncoder.initialRequestCount == 1)
        #expect(initialEncoder.persistRequestCount == 0)
        #expect(retryEncoder.initialRequestCount == 0)
        #expect(retryEncoder.persistRequestCount == 0)

        _ = try #require(try request.persistedOperationRetry())

        #expect(initialEncoder.persistRequestCount == 0)
        #expect(retryEncoder.persistRequestCount == 1)
    }
}

private func formDecodedQueryItems(from url: URL) throws -> [URLEncodedQueryItem] {
    func decode(_ component: Substring) throws -> String {
        let withSpaces = component.replacingOccurrences(of: "+", with: " ")
        return try #require(withSpaces.removingPercentEncoding)
    }

    let query = try #require(url.query(percentEncoded: true))
    return try query.split(separator: "&").map { parameter in
        let components = parameter.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
        let name = try #require(components.first)
        let value = try #require(components.last)
        return try URLEncodedQueryItem(name: decode(name), value: decode(value))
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
                  headerFields: ["Content-Type": "application/json"],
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
