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
        var documentsWriter = try DocumentsWriter(
            configuration: configuration,
            resolvedDocuments: resolvedDocuments
        )
        var schemaWriter = SchemaWriter(
            configuration: configuration,
            schema: schema,
            resolvedDocuments: resolvedDocuments
        )
        let declarations = documentsWriter.topLevelDeclarations + schemaWriter.topLevelDeclarations
        var configuration = configuration
        configuration.output.typeNames = SwiftTypeNames(
            shadowed: Set(declarations.map(\.name.unescaped)),
            passThroughScalars: schemaWriter.passThroughScalars
        )
        documentsWriter.configuration = configuration
        schemaWriter.configuration = configuration
        let supportWriter = SupportWriter(
            configuration: configuration,
            hasMutation: resolvedDocuments.hasMutation,
            hasSubscription: resolvedDocuments.hasSubscription,
            requiresIndirectNullable: resolvedDocuments.requiresIndirectNullable,
            requiresResponseDecodingContext: resolvedDocuments.requiresResponseDecodingContext
        )
        self.supportWriter = supportWriter
        self.configuration = configuration
        self.documentsWriter = documentsWriter
        self.schemaWriter = schemaWriter
        self.topLevelDeclarations = supportWriter.topLevelDeclarations + declarations

        try GeneratedTypeNameValidator(outputPlan: self).validate()
    }

    func write(using fileOutput: FileOutput) throws {
        try documentsWriter.write(using: fileOutput)
        try schemaWriter.write(using: fileOutput)
        try supportWriter.write(using: fileOutput)
    }
}
