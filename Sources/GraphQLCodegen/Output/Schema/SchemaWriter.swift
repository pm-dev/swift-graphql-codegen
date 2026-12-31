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
    let scalarPlans: [String: ScalarPlan]

    var topLevelDeclarations: [GeneratedTypeDeclaration] {
        typePlans.map { type in
            GeneratedTypeDeclaration(
                name: SwiftTypeIdentifier(swiftName: type.name),
                origin: .schema(.type(type.name)),
            )
        }
    }

    init(schema: Schema, resolvedDocuments: ResolvedDocuments, output: Configuration.Output, documentNames: Set<String>) {
        var scalars: [String: ScalarPlan] = [:]
        self.typePlans = resolvedDocuments.usedTypes.sorted().compactMap { name -> TypePlan? in
            if let scalar = schema.typeCache.scalars[name] {
                guard scalar.ast.requiresGeneratedTypeDefinition else { return nil }
                if let plan = ScalarPlan(name: name, output: output, documentNames: documentNames) {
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
        typePlans.removeAll { reserved.contains($0.name) && scalarPlans[$0.name]?.directReference != nil }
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
