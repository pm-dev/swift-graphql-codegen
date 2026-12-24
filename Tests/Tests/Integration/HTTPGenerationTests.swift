import Foundation
import GraphQLCodegen
import Testing

struct HTTPGenerationTests {
    @Test(arguments: [false, true])
    func registeredRequestsNeverIncludeDocument(runtime: Bool) async throws {
        let fixture = try CodegenFixture(
            schema: "type Query { version: String! }",
            documents: ["Version.graphql": "query Version { version }"],
        )
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let persistence = Configuration.Output.Support.HTTPSupport.PersistedOperations.registered(
            operationIdentifierGeneration: runtime ? .runtime : .codegen,
        )
        let configuration = Configuration.configuration(
            input: .input(schemaSource: .SDLSchemaFile(fixture.schemaURL), documentDirectories: [fixture.operationsDirectory]),
            output: .output(
                schema: .schema(directory: fixture.schemaTypesDirectory),
                documents: .documents(),
                support: .support(
                    directory: fixture.directory,
                    HTTPSupport: .httpSupport(persistedOperations: persistence),
                ),
            ),
        )
        try await Codegen(configuration).run()
        let support = try String(contentsOf: fixture.directory.appending(path: "Support.swift"), encoding: .utf8)
        let operation = try String(
            contentsOf: fixture.operationsDirectory.appending(path: "Version.graphql.swift"),
            encoding: .utf8,
        )
        #expect(!support.contains("let query:"))
        #expect(!support.contains("static var document:"))
        #expect(support.contains("import CryptoKit") == runtime)
        #expect(operation.contains("static let document") == runtime)
        #expect(operation.contains("computeOperationIdentifier(for: document)") == runtime)
    }

    @Test(
        arguments: [false, true],
        [
            Configuration.Output.Support.HTTPSupport.PersistedOperations.automatic(),
            .registered(),
            .registered(allowUnregisteredOperations: true),
            nil,
        ],
    )
    func subscriptionRequestOptions(
        enableGETQueries: Bool,
        persistence: Configuration.Output.Support.HTTPSupport.PersistedOperations?,
    ) async throws {
        let support = try await CodegenFixture.generate(
            document: "mutation SetVersion { setVersion(version: \"2\") } subscription Ticks { ticks }",
            schema: """
            type Query { version: String! }
            type Mutation { setVersion(version: String!): String! }
            type Subscription { ticks: Int! }
            """,
            outputRelativePath: "Support/Support.swift",
        ) { configuration in
            configuration.output.documents.operations.minifyDocument = false
            configuration.output.support.HTTPSupport = .httpSupport(
                enableGETQueries: enableGETQueries,
                persistedOperations: persistence,
                subscriptionSupport: true,
            )
        }

        let start = try #require(support.range(of: "subscription: Operation,"))
        let end = try #require(support[start.upperBound...].range(of: "throws where Operation: GraphQLSubscription"))
        let parameters = support[start.lowerBound..<end.lowerBound]
        #expect(!parameters.contains("automaticPersistedOperations"))
        if enableGETQueries {
            #expect(parameters.contains("method: Method = .get()"))
        } else {
            #expect(parameters.contains("bodyEncoder: HTTPBodyEncoder"))
        }
        if case .registered(let allowUnregisteredOperations, _) = persistence {
            #expect(parameters.contains("useRegisteredOperation: Bool = true") == allowUnregisteredOperations)
        }
        #expect(support.contains("Operation.operationIdentifier") == (persistence != nil))
    }
}
