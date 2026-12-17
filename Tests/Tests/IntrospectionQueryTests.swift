import Foundation
import Testing
@testable import GraphQLCodegen

struct IntrospectionQueryTests {
    @Test(arguments: [200, 400, 503])
    func reportsIntrospectionFailures(status: Int) async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [IntrospectionErrorProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let endpoint = try #require(URL(string: "https://example.com/\(status)"))
        let codegen = makeCodegen(source: .introspectionEndpoint(url: endpoint), session: session)
        await #expect {
            try await codegen.run()
        } throws: { error in
            let message = String(describing: error)
            let reason = status == 503 ? "HTTP 503" : "Introspection is disabled for this endpoint."
            return message.contains(reason) && (status == 200 || message.contains("HTTP \(status)"))
        }
    }

    @Test
    func rejectsSchemaWithErrorsBeforeUsingData() async throws {
        let schema = try GraphQLJS().convertSDLSchema("type Query { value: Int }")
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let response = """
        {"data":\(schema.text),"errors":[
          {"message":"Field unavailable","locations":[{"line":3,"column":5}]},
          {"message":"Permission denied"}
        ]}
        """
        try response.write(to: file, atomically: true, encoding: .utf8)
        let codegen = makeCodegen(source: .JSONSchemaFile(file), session: .shared)
        await #expect {
            try await codegen.run()
        } throws: { error in
            String(describing: error).contains("Field unavailable\nline: 3, column: 5\nPermission denied")
        }
    }

    @Test
    func includesDeprecatedMembersFromEverySupportedCollection() throws {
        let query = try GraphQLJS().introspectionQuery()

        #expect(query.contains("directives(includeDeprecated:true)"))
        #expect(query.contains("fields(includeDeprecated:true)"))
        #expect(query.contains("args(includeDeprecated:true)"))
        #expect(query.contains("inputFields(includeDeprecated:true)"))
        #expect(query.contains("enumValues(includeDeprecated:true)"))
        #expect(query.components(separatedBy: "args(includeDeprecated:true)").count == 3)
    }

    @Test
    func requestsAndDecodesSeptember2025IntrospectionFields() throws {
        let query = try GraphQLJS().introspectionQuery()
        let inputObjectData = Data(
            #"{"description":null,"name":"Choice","inputFields":[],"isOneOf":true}"#.utf8
        )
        let inputValueData = Data(
            #"{"name":"oldValue","description":null,"type":{"kind":"SCALAR","name":"String"},"defaultValue":null,"isDeprecated":true,"deprecationReason":"Use newValue."}"#
                .utf8
        )
        let fieldData = Data(
            #"{"name":"oldField","description":null,"args":[],"type":{"kind":"SCALAR","name":"String"},"isDeprecated":true,"deprecationReason":"Use newField."}"#
                .utf8
        )
        let enumValueData = Data(
            #"{"name":"OLD_VALUE","description":null,"isDeprecated":true,"deprecationReason":"Use NEW_VALUE."}"#.utf8
        )

        let inputObject = try JSONDecoder().decode(__Schema.__NamedType.InputObject.self, from: inputObjectData)
        let inputValue = try JSONDecoder().decode(__Schema.__InputValue.self, from: inputValueData)
        let field = try JSONDecoder().decode(__Schema.__Field.self, from: fieldData)
        let enumValue = try JSONDecoder().decode(__Schema.__EnumValue.self, from: enumValueData)

        #expect(query.contains("isOneOf"))
        #expect(query.contains("isDeprecated deprecationReason"))
        #expect(inputObject.isOneOf)
        #expect(inputValue.deprecation?.reason == "Use newValue.")
        #expect(field.deprecation?.reason == "Use newField.")
        #expect(enumValue.deprecation?.reason == "Use NEW_VALUE.")
    }

    @Test
    func rejectsDeprecatedInputValueWithoutReason() {
        let inputValueData = Data(
            #"{"name":"oldValue","description":null,"type":{"kind":"SCALAR","name":"String"},"defaultValue":null,"isDeprecated":true,"deprecationReason":null}"#
                .utf8
        )

        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(__Schema.__InputValue.self, from: inputValueData)
        }
    }

    private func makeCodegen(source: Configuration.Input.SchemaSource, session: URLSession) -> Codegen {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        return Codegen(
            .configuration(
                input: .input(schemaSource: source, documentDirectories: []),
                output: .output(schema: .schema(directory: directory), support: .support(directory: directory))
            ),
            urlSession: session
        )
    }
}

private final class IntrospectionErrorProtocol: URLProtocol {
    // swiftlint:disable:next non_overridable_class_declaration static_over_final_class
    override class func canInit(with _: URLRequest) -> Bool { true }

    // swiftlint:disable:next non_overridable_class_declaration static_over_final_class
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url,
              let status = Int(url.lastPathComponent),
              let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let body = status == 503 ? "Service unavailable" : #"{"errors":[{"message":"Introspection is disabled for this endpoint."}]}"#
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
