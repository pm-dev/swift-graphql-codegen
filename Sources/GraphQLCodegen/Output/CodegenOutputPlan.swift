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
            scalars: configuration.output.schema.scalars,
        )
        var shadowed = Set(documentsWriter.topLevelDeclarations.map(\.name.unescaped))
        shadowed.formUnion(schemaWriter.typePlans.map(\.name))
        var configuration = configuration
        configuration.output.typeNames = SwiftTypeNames(
            topLevel: shadowed,
            directScalars: schemaWriter.directScalars,
            integerType: configuration.output.schema.scalars.integerType,
        )
        // A qualified mapping can appear in both the schema alias and a document.
        let imports = Set(configuration.output.schema.importedModules + configuration.output.documents.importedModules)
        let modules = schemaWriter.directScalars.values.compactMap { mapping -> String? in
            if let module = mapping.module { return module.name }
            let root = String(mapping.typeName.prefix { $0 != "." && $0 != ":" })
            return root != mapping.typeName && imports.contains(root) ? root : nil
        }
        configuration.output.schema.importedModules += modules
        configuration.output.documents.importedModules += modules
        let supportWriter = SupportWriter(
            configuration: configuration,
            httpPlan: httpPlan,
            requiresIndirectNullable: resolvedDocuments.requiresIndirectNullable,
            decodingRequirements: resolvedDocuments.decodingRequirements,
        )
        // Removing a redundant alias leaves the same name occupied by the document or support type.
        schemaWriter.omitConflictingAliases(reserving: documentsWriter.topLevelDeclarations + supportWriter.topLevelDeclarations)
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
