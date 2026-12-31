struct CodegenOutputPlan {
    let supportWriter: SupportWriter
    let documentsWriter: DocumentsWriter
    let schemaWriter: SchemaWriter

    private let schemaConfiguration: Configuration
    private let documentConfiguration: Configuration

    init(
        configuration: Configuration,
        resolvedDocuments: ResolvedDocuments,
        schema: Schema,
    ) throws {
        let httpPlan = try HTTPGenerationPlan(configuration: configuration, documents: resolvedDocuments)
        let documentsWriter = try DocumentsWriter(
            httpPlan: httpPlan,
            outputLocation: configuration.output.documents.directory,
            resolvedDocuments: resolvedDocuments,
        )
        var shadowed = Set(documentsWriter.topLevelDeclarations.map(\.name.unescaped))
        var schemaWriter = SchemaWriter(
            schema: schema,
            resolvedDocuments: resolvedDocuments,
            output: configuration.output,
            documentNames: shadowed,
        )
        shadowed.formUnion(schemaWriter.typePlans.map(\.name))
        var configuration = configuration
        configuration.output.typeNames = SwiftTypeNames(
            topLevel: shadowed,
            integerType: configuration.output.schema.scalars.integerType,
        )
        let supportWriter = SupportWriter(
            configuration: configuration,
            httpPlan: httpPlan,
            requiresIndirectNullable: resolvedDocuments.requiresIndirectNullable,
            decodingRequirements: resolvedDocuments.decodingRequirements,
        )
        // Removing a redundant alias leaves the same name occupied by the document or support type.
        schemaWriter.omitConflictingAliases(reserving: documentsWriter.topLevelDeclarations + supportWriter.topLevelDeclarations)
        configuration.output.typeNames.schemaTypes = Set(schemaWriter.typePlans.map(\.name))
        configuration.output.typeNames.scalarPlans = schemaWriter.scalarPlans
        self.schemaConfiguration = configuration

        var validator = SwiftOutputValidator(
            output: configuration.output,
            documentsWriter: documentsWriter,
            schemaWriter: schemaWriter,
            supportWriter: supportWriter,
        )
        configuration.output = try validator.validateDocuments()

        self.supportWriter = supportWriter
        self.documentConfiguration = configuration
        self.documentsWriter = documentsWriter
        self.schemaWriter = schemaWriter
    }

    func write() async throws {
        let obsolete = try documentsWriter.obsoleteFileURLs(configuration: documentConfiguration)
        try await FileOutput.transaction(removing: obsolete) { fileOutput in
            try await documentsWriter.write(configuration: documentConfiguration, using: fileOutput)
            try schemaWriter.write(configuration: schemaConfiguration, using: fileOutput)
            try supportWriter.write(using: fileOutput)
        }
    }
}
