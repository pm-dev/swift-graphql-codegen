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
    private(set) var scalarPlans: [String: ScalarPlan]

    var topLevelDeclarations: [GeneratedTypeDeclaration] {
        typePlans.map { type in
            GeneratedTypeDeclaration(
                name: SwiftTypeIdentifier(swiftName: type.name),
                origin: .schema(.type(type.name)),
            )
        }
    }

    init(schema: Schema, resolvedDocuments: ResolvedDocuments, output: Configuration.Output) {
        let imports = Set(output.schema.importedModules + output.documents.importedModules)
        var scalars: [String: ScalarPlan] = [:]
        self.typePlans = resolvedDocuments.usedTypes.sorted().compactMap { name -> TypePlan? in
            if let scalar = schema.typeCache.scalars[name] {
                guard scalar.ast.requiresGeneratedTypeDefinition else { return nil }
                if let mapping = output.schema.scalars.scalarMapping[name] {
                    let plan = ScalarPlan(name: name, mapping: mapping, imports: imports)
                    scalars[name] = plan
                    if plan.aliasTarget == nil { return nil }
                }
                return .scalar(scalar)
            }
            if let `enum` = schema.typeCache.enums[name] {
                return `enum`.ast.isSystemType ? nil : .enum(`enum`)
            }
            return schema.typeCache.inputObjects[name].map(TypePlan.inputObject)
        }
        self.scalarPlans = scalars
    }

    mutating func omitConflictingAliases(reserving declarations: [GeneratedTypeDeclaration]) {
        let reserved = Set(declarations.map(\.name.unescaped))
        typePlans.removeAll { type in
            guard reserved.contains(type.name), scalarPlans[type.name]?.directReference != nil else { return false }
            scalarPlans[type.name]?.aliasTarget = nil
            return true
        }
    }

    func write(configuration: Configuration, using fileOutput: FileOutput) throws {
        let schemaConfiguration = configuration.output.schema
        let schemaDirectory = schemaConfiguration.directory
        fileOutput.createDirectory(at: schemaDirectory)

        let imports = schemaConfiguration.importedModules + scalarPlans.values.compactMap(\.importedModule)
        var file = SwiftFileWriter(header: schemaConfiguration.header, importedModules: imports)
        for type in typePlans {
            switch type {
            case .enum(let `enum`):
                file.addType(SchemaEnumBuilder(enum: `enum`))
            case .inputObject(let inputObject):
                file.addType(SchemaInputObjectBuilder(inputObject: inputObject))
            case .scalar(let scalar):
                let target = scalarPlans[type.name]?.aliasTarget ?? configuration.output.typeNames[.string]
                file.addType(SchemaScalarBuilder(scalar: scalar, target: target))
            }
        }
        try file.source(configuration: configuration).body.write(
            to: schemaDirectory.appending(path: "Schema.swift", directoryHint: .notDirectory),
            using: fileOutput,
        )
    }
}
