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
        var schemaWriter = SchemaWriter(
            schema: schema,
            resolvedDocuments: resolvedDocuments,
            output: configuration.output,
        )
        var shadowed = Set(documentsWriter.topLevelDeclarations.map(\.name.unescaped))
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
        configuration.output.typeNames.sameNameScalars = schemaWriter.sameNameScalars
        configuration.output.schema.importedModules += schemaWriter.importedModules
        var validator = SwiftOutputValidator(
            output: configuration.output,
            documentsWriter: documentsWriter,
            schemaWriter: schemaWriter,
            supportWriter: supportWriter,
        )
        configuration.output.typeNames.fragmentAliases = try validator.validateAndResolveFragmentAliases()
        configuration.output.documents.importedModules += validator.documentImports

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
