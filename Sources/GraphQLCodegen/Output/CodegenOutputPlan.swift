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
        let documentsWriter = try DocumentsWriter(resolvedDocuments: resolvedDocuments)
        let schemaWriter = SchemaWriter(
            schema: schema,
            resolvedDocuments: resolvedDocuments,
            scalars: configuration.output.schema.scalars
        )
        let schemaDeclarations = schemaWriter.topLevelDeclarations
        let documentDeclarations = documentsWriter.topLevelDeclarations
        var configuration = configuration
        configuration.output.typeNames = SwiftTypeNames(
            schemaTypeNames: Set(schemaDeclarations.map(\.name)),
            documentTypeNames: Set(documentDeclarations.map(\.name)),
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
        self.supportWriter = supportWriter
        self.configuration = configuration
        self.documentsWriter = documentsWriter
        self.schemaWriter = schemaWriter
        self.topLevelDeclarations = supportWriter.topLevelDeclarations + documentDeclarations + schemaDeclarations

        try SwiftOutputValidator(outputPlan: self).validate()
    }

    func write(using fileOutput: FileOutput) throws {
        try documentsWriter.write(configuration: configuration, using: fileOutput)
        try schemaWriter.write(configuration: configuration, using: fileOutput)
        try supportWriter.write(using: fileOutput)
    }
}
