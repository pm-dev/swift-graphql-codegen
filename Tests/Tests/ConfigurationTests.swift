import Foundation
import GraphQLCodegen
import Testing

struct ConfigurationTests {
    @Test
    func validatesLatestConfigurationAtStartOfRun() async {
        var configuration = Configuration.configuration(
            input: .input(
                schemaSource: .SDLSchemaFile(URL(fileURLWithPath: "/tmp/schema.graphqls")),
                documentDirectories: [],
            ),
            output: .output(
                indentation: .spaces(4),
                schema: .schema(directory: URL(fileURLWithPath: "/tmp/schema")),
                support: .support(directory: URL(fileURLWithPath: "/tmp/support")),
            ),
        )
        configuration.output.indentation = .spaces(-1)

        do {
            try await Codegen(configuration).run()
            Issue.record("Expected codegen to reject the mutated configuration")
        } catch {
            #expect(String(describing: error) == "The indentation space count must not be negative.")
        }
    }

    @Test
    func requiresSendableModelsForHTTP() async {
        do {
            try await generate(modelConformances: [])
            Issue.record("Expected HTTP support to require Sendable models")
        } catch {
            #expect(String(describing: error) == """
            HTTP support requires output.documents.modelConformances to include Sendable.
            """)
        }
    }

    @Test(arguments: [([], "Decodable"), (["Sendable"], "Decodable, Sendable"), (["Encodable"], "Codable")])
    func alwaysDecodesResponsesAndFragments(_ conformances: [String], expected: String) async throws {
        let output = try await CodegenFixture.generate(
            document: "query Viewer { ...Summary } fragment Summary on Query { version }",
            schema: "type Query { version: String! }",
        ) {
            $0.output.documents.modelConformances = conformances
            $0.output.support.HTTPSupport = nil
        }
        #expect(output.contains("struct Data: \(expected) {"))
        #expect(output.contains("struct Summary: \(expected) {"))
    }

    @Test(arguments: ["Encodable", "Sendable"])
    func rejectsVariablesMissingRequiredHTTPConformance(_ missingConformance: String) async {
        do {
            try await generate(variableConformances: ["Encodable", "Sendable"].filter { $0 != missingConformance })
            Issue.record("Expected HTTP variables to require \(missingConformance)")
        } catch {
            #expect(String(describing: error) == """
            HTTP support requires output.documents.operations.variables.conformances to include Encodable and Sendable.
            """)
        }
    }

    @Test(arguments: ["", "Swift.", "Swift::"], [false, true])
    func acceptsEquivalentRequiredHTTPConformances(_ prefix: String, codable: Bool) async throws {
        let response = codable ? "Codable" : "Decodable"
        let variables = codable ? "Codable" : "Encodable"
        try await generate(
            modelConformances: ["\(prefix)\(response)", "@unchecked \(prefix)Sendable"],
            variableConformances: ["\(prefix)\(variables)", "\(prefix)Sendable"],
        )
    }

    @Test
    func allowsMissingOperationConformancesWithoutHTTPSupport() async throws {
        try await generate(modelConformances: [], variableConformances: [], httpSupport: nil)
    }

    @Test
    func skipsHTTPRequirementsForDisabledSubscriptions() async throws {
        try await generate(
            document: "subscription Watch($id: ID!) { ticks(id: $id) }",
            modelConformances: [],
            variableConformances: [],
        )
    }

    @Test
    func ignoresVariablesUsedOnlyByDisabledSubscriptions() async throws {
        try await generate(
            document: "query Read { version } subscription Watch($id: ID!) { ticks(id: $id) }",
            variableConformances: [],
        )
    }

    private func generate(
        document: String = "query Read($id: ID!) { value(id: $id) }",
        modelConformances: [String] = ["Sendable"],
        variableConformances: [String] = ["Encodable", "Sendable"],
        httpSupport: Configuration.Output.Support.HTTPSupport? = .httpSupport(),
    ) async throws {
        try await CodegenFixture.generate(
            document: document,
            schema: """
            type Query { version: String! value(id: ID!): String! }
            type Subscription { ticks(id: ID!): Int! }
            """,
        ) { configuration in
            configuration.output.documents.modelConformances = modelConformances
            configuration.output.documents.operations.variables.conformances = variableConformances
            configuration.output.support.HTTPSupport = httpSupport
        }
    }
}
