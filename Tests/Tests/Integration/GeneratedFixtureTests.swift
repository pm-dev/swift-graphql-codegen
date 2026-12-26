import Foundation
import GraphQLCodegen
import Testing

struct GeneratedFixtureTests {
    private static let testsDirectory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent() // Inside 'Integration'
        .deletingLastPathComponent() // Inside 'Tests'
        .deletingLastPathComponent() // Inside root 'Tests'

    private let definitionsDirectory = GeneratedFixtureTests.testsDirectory
        .appending(path: "Fixtures/Definitions/Integration", directoryHint: .isDirectory)
    private let expectedDirectory = GeneratedFixtureTests.testsDirectory
        .appending(path: "Fixtures/Generated", directoryHint: .isDirectory)

    @Test
    func generatesCodeForValidSchemaAndDocument() async throws {
        let generatedDirectory = FileManager.default.temporaryDirectory.appending(
            path: UUID().uuidString,
            directoryHint: .isDirectory,
        )
        try FileManager.default.createDirectory(at: generatedDirectory, withIntermediateDirectories: true)
        defer {
            // Best-effort test cleanup; retaining a temporary directory does not affect test behavior.
            try? FileManager.default.removeItem(at: generatedDirectory)
        }
        let operationsDirectory = generatedDirectory.appending(path: "Operations", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: operationsDirectory, withIntermediateDirectories: true)
        for operationFile in [
            "NodeQuery.graphql",
            "SetStateMutation.graphql",
            "StateChangedSubscription.graphql",
        ] {
            try FileManager.default.copyItem(
                at: definitionsDirectory.appending(
                    path: "Operations/\(operationFile)",
                    directoryHint: .notDirectory,
                ),
                to: operationsDirectory.appending(path: operationFile, directoryHint: .notDirectory),
            )
        }
        try await Codegen(
            .configuration(
                input: .input(
                    schemaSource: .SDLSchemaFile(
                        definitionsDirectory.appending(
                            path: "schema.sdl",
                            directoryHint: .notDirectory,
                        ),
                    ),
                    documentDirectories: [operationsDirectory],
                ),
                output: .output(
                    schema: .schema(
                        directory: generatedDirectory.appending(path: "SchemaTypes", directoryHint: .isDirectory),
                        enums: .enums(
                            conformances: ["Encodable", "Sendable", "CaseIterable"],
                            caseConversion: .conversion(from: .macro, to: .lowerCamel),
                        ),
                    ),
                    documents: .documents(
                        directory: .directory(
                            operationsDirectory,
                        ),
                    ),
                    support: .support(
                        directory: generatedDirectory.appending(path: "Support", directoryHint: .isDirectory),
                        HTTPSupport: .httpSupport(
                            enableGETQueries: true,
                            persistedOperations: .automatic(),
                            subscriptionSupport: true,
                        ),
                    ),
                ),
            ),
        ).run()
        for path in [
            "Operations/StateChangedSubscription.graphql.swift",
            "Operations/NodeQuery.graphql.swift",
            "Operations/SetStateMutation.graphql.swift",
            "SchemaTypes/Schema.swift",
            "Support/Support.swift",
        ] {
            let expected = try String(contentsOf: expectedDirectory.appending(path: path), encoding: .utf8)
            let generated = try String(contentsOf: generatedDirectory.appending(path: path), encoding: .utf8)
            #expect(generated == expected, "\(path)")
        }
    }
}
