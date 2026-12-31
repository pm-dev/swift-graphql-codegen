import Foundation
import GraphQLCodegen

@main
enum StarwarsCodegen {
    private static let clientDirectory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent() // In Codegen
        .deletingLastPathComponent() // In Sources
        .deletingLastPathComponent() // In GraphQL
        .deletingLastPathComponent() // In Packages
        .deletingLastPathComponent() // In client

    private static let generatedDirectory = clientDirectory
        .appending(path: "Packages/GraphQL/Sources/GraphQL/Generated", directoryHint: .isDirectory)

    private static let schemaURL = clientDirectory
        .deletingLastPathComponent()
        .appending(path: "server/src/schema.graphql", directoryHint: .notDirectory)

    private static let registeredOperationsManifestURL = schemaURL
        .deletingLastPathComponent()
        .appending(path: "registered-operations.generated.json", directoryHint: .notDirectory)

    static func main() async throws {
        let documents = clientDirectory.appending(path: "iOS/GraphQL", directoryHint: .isDirectory)
        let input = Configuration.Input.input(
            schemaSource: .SDLSchemaFile(schemaURL),
            documentDirectories: [documents]
        )
        let schema = Configuration.Output.Schema.schema(
            directory: generatedDirectory,
            scalars: .scalars(scalarMapping: ["ID": .scalar(typeName: "GraphQLID")]),
            enums: .enums(
                conformances: ["Encodable", "Sendable", "CaseIterable"],
                caseConversion: .conversion(from: .macro, to: .lowerCamel)
            ),
            accessLevel: .public
        )
        let httpSupport = Configuration.Output.Support.HTTPSupport.httpSupport(
            enableGETQueries: true,
            persistedOperations: .registered(
                allowUnregisteredOperations: true,
                operationIdentifierGeneration: .codegen
            ),
            subscriptionSupport: true
        )
        let output = Configuration.Output.output(
            schema: schema,
            documents: .documents(importedModules: ["GraphQL"]),
            support: .support(
                directory: generatedDirectory,
                accessLevel: .public,
                HTTPSupport: httpSupport
            )
        )
        let codegen = Codegen(.configuration(input: input, output: output))
        try await codegen.run()

        // Normally you would run this step only for a release
        try await codegen.generatePersistedOperationManifestFile(at: registeredOperationsManifestURL)
    }
}
