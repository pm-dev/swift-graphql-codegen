struct CodegenOutputPlan {
    let supportWriter: SupportWriter
    let documentsWriter: DocumentsWriter
    let schemaWriter: SchemaWriter

    let configuration: Configuration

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
        let schemaWriter = SchemaWriter(
            schema: schema,
            resolvedDocuments: resolvedDocuments,
            output: configuration.output,
            documentNames: shadowed,
        )
        shadowed.formUnion(schemaWriter.topLevelDeclarations.map(\.name.unescaped))
        var configuration = configuration
        configuration.output.typeNames = SwiftTypeNames(
            topLevel: shadowed,
            passThroughScalars: schemaWriter.passThroughScalars,
            integerType: configuration.output.schema.scalars.integerType,
        )
        let supportWriter = SupportWriter(
            configuration: configuration,
            httpPlan: httpPlan,
            requiresIndirectNullable: resolvedDocuments.requiresIndirectNullable,
            decodingRequirements: resolvedDocuments.decodingRequirements,
        )
        var validator = SwiftOutputValidator(
            output: configuration.output,
            documentsWriter: documentsWriter,
            schemaWriter: schemaWriter,
            supportWriter: supportWriter,
        )
        configuration.output.typeNames.fragmentAliases = try validator.validateAndResolveFragmentAliases()

        self.supportWriter = supportWriter
        self.configuration = configuration
        self.documentsWriter = documentsWriter
        self.schemaWriter = schemaWriter
    }

    func write() async throws {
        let obsolete = try documentsWriter.obsoleteFileURLs(configuration: configuration)
        try await FileOutput.transaction(removing: obsolete) { fileOutput in
            try await documentsWriter.write(configuration: configuration, using: fileOutput)
            try schemaWriter.write(configuration: configuration, using: fileOutput)
            try supportWriter.write(using: fileOutput)
        }
    }
}
