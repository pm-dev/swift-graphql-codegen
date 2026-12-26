import Foundation

public struct Codegen: Sendable {
    struct Error: Swift.Error, CustomStringConvertible {
        let description: String
    }

    private struct PreparedInput {
        let documents: ResolvedDocuments
        let schema: Schema
        let deprecationDiagnostics: [DeprecationUsageValidator.Diagnostic]
    }

    private let configuration: Configuration
    private let urlSession: URLSession

    public init(_ configuration: Configuration, urlSession: URLSession = .shared) {
        self.configuration = configuration
        self.urlSession = urlSession
    }

    /// Writes a persisted-operation manifest without generating or modifying Swift output files.
    ///
    /// Operation bodies use the document formatting configured for generated operations.
    public func generatePersistedOperationManifestFile(at manifestURL: URL) async throws {
        let manifest = try await PersistedOperationManifest(documents: prepareInput().documents)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(manifest)
        try FileManager.default.createDirectory(
            at: manifestURL.deletingLastPathComponent(),
            withIntermediateDirectories: true,
        )
        try data.write(to: manifestURL, options: .atomic)
    }

    public func run() async throws {
        let start = ContinuousClock.now
        let preparedInput = try await prepareInput()
        let outputPlan = try CodegenOutputPlan(
            configuration: configuration,
            resolvedDocuments: preparedInput.documents,
            schema: preparedInput.schema,
        )
        for diagnostic in preparedInput.deprecationDiagnostics {
            print("Warning: \(diagnostic)")
        }

        try await outputPlan.write()
        print("Codegen completed in \(start.duration(to: .now))")
    }

    private func prepareInput() async throws -> PreparedInput {
        try configuration.validate()

        let graphQLJS = try GraphQLJS()
        let loadedSchema = try await SchemaLoader(
            configuration: configuration,
            graphQLJS: graphQLJS,
            urlSession: urlSession,
        ).load()
        let documents = try DocumentsLoader(
            configuration: configuration,
            graphQLJS: graphQLJS,
        ).load()

        let deprecationDiagnostics = try DeprecationUsageValidator(
            documents: documents,
            graphQLJS: graphQLJS,
            policy: configuration.input.deprecationPolicy,
            schemaJSON: loadedSchema.schemaJSON,
        ).validate()

        try DocumentsValidator(
            schemaJSON: loadedSchema.schemaJSON,
            documents: documents,
            graphQLJS: graphQLJS,
        ).validate()

        let resolvedDocuments = try DocumentsResolver(
            schema: loadedSchema.schema,
            documents: documents,
            graphQLJS: graphQLJS,
            minifyDocument: configuration.output.documents.operations.minifyDocument,
            decodeResponses: configuration.output.documents.operations.responseData.conformances.includesDecodable,
            decodeFragments: configuration.output.documents.fragments.conformances.includesDecodable,
        ).resolve()
        return PreparedInput(
            documents: resolvedDocuments,
            schema: loadedSchema.schema,
            deprecationDiagnostics: deprecationDiagnostics,
        )
    }
}
