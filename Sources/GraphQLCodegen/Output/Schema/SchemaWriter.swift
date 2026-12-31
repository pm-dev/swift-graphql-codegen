import Foundation

struct SchemaWriter {
    enum TypePlan {
        case `enum`(Schema.Enum)
        case inputObject(Schema.InputObject)
        case scalar(Schema.Scalar)

        var name: String {
            switch self {
            case .enum(let `enum`): `enum`.ast.name
            case .inputObject(let inputObject): inputObject.ast.name
            case .scalar(let scalar): scalar.ast.name
            }
        }
    }

    private(set) var typePlans: [TypePlan]
    let importedModules: Set<String>
    let sameNameScalars: [String: Configuration.Output.Schema.Scalars.Scalar]

    var topLevelDeclarations: [GeneratedTypeDeclaration] {
        typePlans.map { type in
            GeneratedTypeDeclaration(
                name: SwiftTypeIdentifier(swiftName: type.name),
                origin: .schema(.type(type.name)),
            )
        }
    }

    init(schema: Schema, resolvedDocuments: ResolvedDocuments, output: Configuration.Output) {
        let imports = output.schema.importedModules + output.documents.importedModules
        var importedModules: Set<String> = []
        var sameNameScalars: [String: Configuration.Output.Schema.Scalars.Scalar] = [:]
        self.typePlans = resolvedDocuments.usedTypes.sorted().compactMap { name -> TypePlan? in
            if let scalar = schema.typeCache.scalars[name] {
                guard scalar.ast.requiresGeneratedTypeDefinition else { return nil }
                guard let mapping = output.schema.scalars.scalarMapping[name] else { return .scalar(scalar) }
                if let module = mapping.importedModule(in: imports) { importedModules.insert(module) }
                let type = mapping.typeName
                guard type == name || type.hasSuffix(".\(name)") || type.hasSuffix("::\(name)") else { return .scalar(scalar) }
                sameNameScalars[name] = mapping
                if type[...].withoutSwiftModulePrefix == name {
                    guard let module = mapping.aliasModule, module != "Swift" else { return nil }
                    importedModules.insert(module)
                }
                return .scalar(scalar)
            }
            if let `enum` = schema.typeCache.enums[name] {
                return `enum`.ast.isSystemType ? nil : .enum(`enum`)
            }
            return schema.typeCache.inputObjects[name].map(TypePlan.inputObject)
        }
        self.importedModules = importedModules
        self.sameNameScalars = sameNameScalars
    }

    mutating func omitConflictingAliases(reserving declarations: [GeneratedTypeDeclaration]) {
        let reserved = Set(declarations.map(\.name.unescaped))
        typePlans.removeAll { sameNameScalars[$0.name] != nil && reserved.contains($0.name) }
    }

    func write(configuration: Configuration, using fileOutput: FileOutput) throws {
        let schemaConfiguration = configuration.output.schema
        let schemaDirectory = schemaConfiguration.directory
        fileOutput.createDirectory(at: schemaDirectory)

        var file = SwiftFileWriter(header: schemaConfiguration.header, importedModules: schemaConfiguration.importedModules)
        for type in typePlans {
            switch type {
            case .enum(let `enum`):
                file.addType(SchemaEnumBuilder(enum: `enum`))
            case .inputObject(let inputObject):
                file.addType(SchemaInputObjectBuilder(inputObject: inputObject))
            case .scalar(let scalar):
                file.addType(SchemaScalarBuilder(scalar: scalar))
            }
        }
        try file.source(configuration: configuration).body.write(
            to: schemaDirectory.appending(path: "Schema.swift", directoryHint: .notDirectory),
            using: fileOutput,
        )
    }
}
