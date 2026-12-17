struct CodegenOutputPlan {
    let supportWriter: SupportWriter
    let documentsWriter: DocumentsWriter
    let schemaWriter: SchemaWriter

    let configuration: Configuration
    let topLevelDeclarations: [GeneratedTypeDeclaration]

    init(
        configuration: Configuration,
        resolvedDocuments: ResolvedDocuments,
        schema: Schema
    ) throws {
        let documentsWriter = try DocumentsWriter(
            outputLocation: configuration.output.documents.directory,
            resolvedDocuments: resolvedDocuments
        )
        let schemaWriter = SchemaWriter(
            schema: schema,
            resolvedDocuments: resolvedDocuments,
            scalars: configuration.output.schema.scalars
        )
        let declarations = documentsWriter.topLevelDeclarations + schemaWriter.topLevelDeclarations
        var configuration = configuration
        configuration.output.typeNames = SwiftTypeNames(
            shadowed: Set(declarations.map(\.name.unescaped)),
            passThroughScalars: schemaWriter.passThroughScalars,
            integerType: configuration.output.schema.scalars.integerType
        )
        let supportWriter = SupportWriter(
            configuration: configuration,
            hasMutation: resolvedDocuments.hasMutation,
            hasSubscription: resolvedDocuments.hasSubscription,
            requiresIndirectNullable: resolvedDocuments.requiresIndirectNullable,
            requiresResponseDecodingContext: resolvedDocuments.requiresResponseDecodingContext
        )
        let scopes = documentsWriter.selectionSetScopes(in: configuration.output.documents)
        self.topLevelDeclarations = supportWriter.topLevelDeclarations + declarations
        configuration.output.typeNames.fragmentAliases = SwiftTypeNames.resolveFragmentAliases(
            in: scopes,
            reserving: topLevelDeclarations
        )
        self.supportWriter = supportWriter
        self.configuration = configuration
        self.documentsWriter = documentsWriter
        self.schemaWriter = schemaWriter

        try SwiftOutputValidator(outputPlan: self).validate(scopes: scopes)
    }

    func write() throws {
        let obsolete = try documentsWriter.obsoleteFileURLs(configuration: configuration)
        try FileOutput.transaction(removing: obsolete) { fileOutput in
            try documentsWriter.write(configuration: configuration, using: fileOutput)
            try schemaWriter.write(configuration: configuration, using: fileOutput)
            try supportWriter.write(using: fileOutput)
        }
    }
}
