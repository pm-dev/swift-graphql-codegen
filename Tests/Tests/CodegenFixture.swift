import Foundation
import GraphQLCodegen
import Testing

struct CodegenFixture {
    @discardableResult
    static func generate(
        document: String,
        schema: String,
        outputRelativePath: String = "Operations/Viewer.graphql.swift",
        configure: (inout Configuration) -> Void = { _ in },
    ) async throws -> String {
        let fixture = try CodegenFixture(schema: schema, documents: ["Viewer.graphql": document])
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        var configuration = fixture.configuration
        configure(&configuration)
        try await Codegen(configuration).run()
        return try String(
            contentsOf: fixture.directory.appending(path: outputRelativePath, directoryHint: .notDirectory),
            encoding: .utf8,
        )
    }

    let directory: URL
    let operationsDirectory: URL
    let schemaTypesDirectory: URL
    let schemaURL: URL

    var configuration: Configuration {
        .configuration(
            input: .input(
                schemaSource: .SDLSchemaFile(schemaURL),
                documentDirectories: [operationsDirectory],
            ),
            output: .output(
                schema: .schema(directory: schemaTypesDirectory),
                documents: .documents(directory: .directory(operationsDirectory)),
                support: .support(directory: directory.appending(path: "Support", directoryHint: .isDirectory)),
            ),
        )
    }

    init(schema: String, documents: [String: String]) throws {
        self.directory = FileManager.default.temporaryDirectory.appending(
            path: UUID().uuidString,
            directoryHint: .isDirectory,
        )
        self.operationsDirectory = directory.appending(path: "Operations", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: operationsDirectory, withIntermediateDirectories: true)
        self.schemaURL = directory.appending(path: "schema.sdl", directoryHint: .notDirectory)
        try schema.write(to: schemaURL, atomically: true, encoding: .utf8)
        for (fileName, sourceText) in documents {
            try sourceText.write(
                to: operationsDirectory.appending(path: fileName, directoryHint: .notDirectory),
                atomically: true,
                encoding: .utf8,
            )
        }
        self.schemaTypesDirectory = directory.appending(path: "SchemaTypes", directoryHint: .isDirectory)
    }
}

func expectCodegenError(
    containing expectedDescription: String,
    operation: () async throws -> Void,
) async {
    await expectCodegenError(containing: [expectedDescription], operation: operation)
}

func expectCodegenError(
    containing expectedDescriptions: [String],
    operation: () async throws -> Void,
) async {
    do {
        try await operation()
        Issue.record("Expected code generation to fail")
    } catch {
        for expectedDescription in expectedDescriptions {
            #expect(String(describing: error).contains(expectedDescription))
        }
    }
}
