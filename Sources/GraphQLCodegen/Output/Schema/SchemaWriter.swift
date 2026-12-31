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
    let directScalars: [String: Configuration.Output.Schema.Scalars.Scalar]

    var topLevelDeclarations: [GeneratedTypeDeclaration] {
        typePlans.map { type in
            GeneratedTypeDeclaration(
                name: SwiftTypeIdentifier(swiftName: type.name),
                origin: .schema(.type(type.name)),
            )
        }
    }

    init(schema: Schema, resolvedDocuments: ResolvedDocuments, scalars: Configuration.Output.Schema.Scalars) {
        var directScalars: [String: Configuration.Output.Schema.Scalars.Scalar] = [:]
        self.typePlans = resolvedDocuments.usedTypes.sorted().compactMap { name -> TypePlan? in
            if let scalar = schema.typeCache.scalars[name] {
                guard scalar.ast.requiresGeneratedTypeDefinition else { return nil }
                guard let mapping = scalars.scalarMapping[name] else { return .scalar(scalar) }
                let alias = mapping.alias(for: name)
                if alias != .required { directScalars[name] = mapping }
                return alias == .none ? nil : .scalar(scalar)
            }
            if let `enum` = schema.typeCache.enums[name] {
                return `enum`.ast.isSystemType ? nil : .enum(`enum`)
            }
            return schema.typeCache.inputObjects[name].map(TypePlan.inputObject)
        }
        self.directScalars = directScalars
    }

    mutating func omitConflictingAliases(reserving declarations: [GeneratedTypeDeclaration]) {
        let reserved = Set(declarations.map(\.name.unescaped))
        typePlans.removeAll { directScalars[$0.name] != nil && reserved.contains($0.name) }
    }

    func write(configuration: Configuration, using fileOutput: FileOutput) throws {
        let schemaConfiguration = configuration.output.schema
        let schemaDirectory = schemaConfiguration.directory
        fileOutput.createDirectory(at: schemaDirectory)

        var importedModules = schemaConfiguration.importedModules
        for type in typePlans {
            guard case .scalar(let scalar) = type else { continue }
            if let module = schemaConfiguration.scalars.scalarMapping[scalar.ast.name]?.module {
                importedModules.append(module.name)
            }
        }

        var file = SwiftFileWriter(header: schemaConfiguration.header, importedModules: importedModules)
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
