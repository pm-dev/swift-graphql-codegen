import Foundation
import GraphQLCodegen
import Testing

struct OutputTransactionTests {
    @Test
    func rejectsFileAsDocumentRootWithoutModifyingOutput() async throws {
        let fixture = try makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }

        var configuration = configuration(for: fixture)
        try await Codegen(configuration).run()
        let document = fixture.output.appending(path: "Operations/Value.graphql.swift")
        let original = try Data(contentsOf: document)

        let file = fixture.operations.appending(path: "Value.graphql")
        configuration.input.documentDirectories = [file]
        await #expect {
            try await Codegen(configuration).run()
        } throws: { error in
            String(describing: error) == "Expected a directory, found a file: \(file.path)"
        }
        #expect(try Data(contentsOf: document) == original)
    }

    @Test
    func preservesUnchangedOutputAcrossCaseOnlyRenames() async throws {
        let fixture = try makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }

        let configuration = configuration(for: fixture)
        try await Codegen(configuration).run()
        let directory = fixture.output.appending(path: "Operations")
        let original = try Data(contentsOf: directory.appending(path: "Value.graphql.swift"))
        try FileManager.default.moveItem(
            at: fixture.operations.appending(path: "Value.graphql"),
            to: fixture.operations.appending(path: "value.graphql"),
        )
        try await Codegen(configuration).run()

        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path) == ["value.graphql.swift"])
        #expect(try Data(contentsOf: directory.appending(path: "value.graphql.swift")) == original)
    }

    @Test
    func preservesDirectoryAtGeneratedDocumentPath() async throws {
        let fixture = try makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }

        let directory = fixture.output.appending(path: "Operations/Value.graphql.swift", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appending(path: "README.md")
        let contents = Data("Keep this file.".utf8)
        try contents.write(to: file)

        let configuration = configuration(for: fixture)
        await #expect(throws: CocoaError.self) {
            try await Codegen(configuration).run()
        }
        #expect(try Data(contentsOf: file) == contents)
    }

    @Test
    func preservesUnchangedDocumentWhenOutputDirectoryUsesARelativeURL() async throws {
        let fixture = try makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }

        let directory = URL(filePath: "Operations", directoryHint: .isDirectory, relativeTo: fixture.output)
        let configuration = configuration(for: fixture, documentsDirectory: directory)
        try await Codegen(configuration).run()

        let file = directory.appending(path: "Value.graphql.swift")
        let timestamp = Date(timeIntervalSince1970: 1_000_000_000)
        try FileManager.default.setAttributes([.modificationDate: timestamp], ofItemAtPath: file.path)

        try await Codegen(configuration).run()

        let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
        #expect(attributes[.modificationDate] as? Date == timestamp)
    }

    @Test
    func removesObsoleteGeneratedDocumentsAndPreservesOtherFiles() async throws {
        let fixture = try makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }

        let configuration = configuration(for: fixture)
        try await Codegen(configuration).run()

        let documentsDirectory = fixture.output.appending(
            path: "Operations",
            directoryHint: .isDirectory,
        )
        let generatedDocument = documentsDirectory.appending(
            path: "Value.graphql.swift",
            directoryHint: .notDirectory,
        )
        let unrelatedFile = documentsDirectory.appending(
            path: "README.md",
            directoryHint: .notDirectory,
        )
        let unrelatedContents = "Keep this file.\n"
        try Data(unrelatedContents.utf8).write(to: unrelatedFile)

        #expect(FileManager.default.fileExists(atPath: generatedDocument.path(percentEncoded: false)))

        try FileManager.default.removeItem(
            at: fixture.operations.appending(path: "Value.graphql", directoryHint: .notDirectory),
        )
        try await Codegen(configuration).run()

        #expect(!FileManager.default.fileExists(atPath: generatedDocument.path(percentEncoded: false)))
        #expect(try String(contentsOf: unrelatedFile, encoding: .utf8) == unrelatedContents)
    }

    @Test
    func regeneratesSchemaUsingConfiguredScalarMappings() async throws {
        let fixture = try makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }

        let schemaDirectory = fixture.output.appending(
            path: "Schema",
            directoryHint: .isDirectory,
        )
        try FileManager.default.createDirectory(
            at: schemaDirectory,
            withIntermediateDirectories: true,
        )
        let schemaURL = schemaDirectory.appending(
            path: "Schema.swift",
            directoryHint: .notDirectory,
        )
        try Data("typealias Custom = UUID\n".utf8).write(to: schemaURL)
        let unrelatedURL = schemaDirectory.appending(
            path: "README.md",
            directoryHint: .notDirectory,
        )
        let unrelatedContents = "Keep this file.\n"
        try Data(unrelatedContents.utf8).write(to: unrelatedURL)

        var configuration = configuration(
            for: fixture,
            schema: .schema(
                directory: schemaDirectory,
                header: "// generated schema",
                importedModules: ["Swift"],
                scalars: .scalars(
                    scalarMapping: ["Custom": .scalar(typeName: "UUID", module: .module(name: "Foundation"))],
                ),
            ),
            documentsDirectory: schemaDirectory,
            supportDirectory: schemaDirectory,
        )
        try await Codegen(configuration).run()

        let generatedSource = try String(contentsOf: schemaURL, encoding: .utf8)
        #expect(generatedSource.hasPrefix("// generated schema\n"))
        #expect(generatedSource.contains("import Foundation\n"))
        #expect(generatedSource.contains("import Swift\n"))
        #expect(generatedSource.contains("typealias Custom = UUID"))
        #expect(generatedSource.contains("typealias ID = String"))
        #expect(generatedSource.contains("enum Choice"))
        #expect(generatedSource.contains("struct Filter"))
        #expect(try String(contentsOf: unrelatedURL, encoding: .utf8) == unrelatedContents)
        let supportSource = try String(
            contentsOf: schemaDirectory.appending(path: "Support.swift", directoryHint: .notDirectory),
            encoding: .utf8,
        )
        #expect(supportSource.hasPrefix("// @generated\nimport Foundation\n\n"))
        #expect(supportSource.contains("struct AnyEncodable"))
        #expect(supportSource.contains("protocol GraphQLQuery"))
        #expect(supportSource.contains("extension URLSession"))
        let generatedFiles = try FileManager.default.contentsOfDirectory(
            atPath: schemaDirectory.path(percentEncoded: false),
        )
        #expect(generatedFiles.sorted() == ["README.md", "Schema.swift", "Support.swift", "Value.graphql.swift"])

        configuration.output.schema.scalars.scalarMapping = [
            "Custom": .scalar(typeName: "URL", module: .module(name: "Foundation", prefix: true)),
            "ID": .scalar(typeName: "Int"),
        ]
        try await Codegen(configuration).run()

        let updatedSource = try String(contentsOf: schemaURL, encoding: .utf8)
        #expect(updatedSource.contains("import Foundation\n"))
        #expect(updatedSource.contains("import Swift\n"))
        #expect(updatedSource.contains("typealias Custom = Foundation.URL"))
        #expect(updatedSource.contains("typealias ID = Int"))
        #expect(try String(contentsOf: unrelatedURL, encoding: .utf8) == unrelatedContents)
    }

    @Test
    func restoresSchemaAfterCommitFailure() async throws {
        let fixture = try makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }

        let generatedSchemaDirectory = fixture.output.appending(
            path: "Schema/Generated",
            directoryHint: .isDirectory,
        )
        try FileManager.default.createDirectory(at: generatedSchemaDirectory, withIntermediateDirectories: true)
        let sentinelURL = generatedSchemaDirectory.appending(path: "sentinel.txt", directoryHint: .notDirectory)
        let sentinel = "existing output\n"
        try Data(sentinel.utf8).write(to: sentinelURL)
        let schemaURL = generatedSchemaDirectory.appending(path: "Schema.swift", directoryHint: .notDirectory)
        let existingSchema = "typealias Custom = UUID\n"
        try Data(existingSchema.utf8).write(to: schemaURL)

        let blockingFile = fixture.root.appending(path: "0-blocker", directoryHint: .notDirectory)
        try Data().write(to: blockingFile)
        let configuration = configuration(
            for: fixture,
            schema: .schema(directory: generatedSchemaDirectory),
            supportDirectory: blockingFile.appending(path: "Support", directoryHint: .isDirectory),
        )

        var failed = false
        do {
            try await Codegen(configuration).run()
        } catch {
            failed = true
        }

        #expect(failed)
        #expect(try String(contentsOf: sentinelURL, encoding: .utf8) == sentinel)
        #expect(try String(contentsOf: schemaURL, encoding: .utf8) == existingSchema)
    }

    private func configuration(
        for fixture: Fixture,
        schema: Configuration.Output.Schema? = nil,
        documentsDirectory: URL? = nil,
        supportDirectory: URL? = nil,
    ) -> Configuration {
        .configuration(
            input: .input(
                schemaSource: .SDLSchemaFile(fixture.schema),
                documentDirectories: [fixture.operations],
            ),
            output: .output(
                schema: schema ?? .schema(
                    directory: fixture.output.appending(path: "Schema", directoryHint: .isDirectory),
                ),
                documents: .documents(
                    directory: .directory(
                        documentsDirectory ?? fixture.output.appending(path: "Operations", directoryHint: .isDirectory),
                    ),
                ),
                support: .support(
                    directory: supportDirectory ?? fixture.output.appending(path: "Support", directoryHint: .isDirectory),
                ),
            ),
        )
    }

    private func makeFixture() throws -> Fixture {
        let root = FileManager.default.temporaryDirectory.appending(
            path: UUID().uuidString,
            directoryHint: .isDirectory,
        )
        let definitions = root.appending(path: "Definitions", directoryHint: .isDirectory)
        let operations = definitions.appending(path: "Operations", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: operations, withIntermediateDirectories: true)
        let schema = definitions.appending(path: "schema.sdl", directoryHint: .notDirectory)
        try Data(
            """
            scalar Custom
            enum Choice { A }
            input Filter { value: Custom, choice: Choice }
            type Query { id: ID!, value(filter: Filter): Custom! }
            """.utf8,
        ).write(to: schema)
        try Data(
            """
            query Value($filter: Filter) {
              id
              value(filter: $filter)
            }
            """.utf8,
        ).write(to: operations.appending(path: "Value.graphql", directoryHint: .notDirectory))
        return Fixture(
            root: root,
            schema: schema,
            operations: operations,
            output: root.appending(path: "Output", directoryHint: .isDirectory),
        )
    }
}

private struct Fixture {
    let root: URL
    let schema: URL
    let operations: URL
    let output: URL
}
