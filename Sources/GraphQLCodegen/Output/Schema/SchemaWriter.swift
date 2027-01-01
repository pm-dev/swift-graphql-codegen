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

    let typePlans: [TypePlan]
    let importedModules: [String]
    let passThroughScalars: [String: String]
    let topLevelDeclarations: [GeneratedTypeDeclaration]

    init(schema: Schema, resolvedDocuments: ResolvedDocuments, configuration: Configuration.Output.Schema) {
        var importedModules = configuration.importedModules
        var passThroughScalars: [String: String] = [:]
        self.typePlans = resolvedDocuments.usedTypes.sorted().compactMap { name -> TypePlan? in
            if let scalar = schema.typeCache.scalars[name] {
                guard scalar.ast.requiresGeneratedTypeDefinition else { return nil }
                let mapping = configuration.scalars.scalarMapping[name]
                if let type = mapping?.passThroughType(named: name) {
                    passThroughScalars[name] = type
                    return nil
                }
                if let module = mapping?.module(for: name) {
                    importedModules.append(module.name)
                }
                return .scalar(scalar)
            }
            if let `enum` = schema.typeCache.enums[name] {
                return `enum`.ast.isSystemType ? nil : .enum(`enum`)
            }
            return schema.typeCache.inputObjects[name].map(TypePlan.inputObject)
        }
        self.importedModules = importedModules
        self.passThroughScalars = passThroughScalars
        self.topLevelDeclarations = typePlans.map { type in
            GeneratedTypeDeclaration(
                name: SwiftTypeIdentifier(swiftName: type.name),
                origin: .schema(.type(type.name)),
            )
        }
    }

    func write(configuration: Configuration, using fileOutput: FileOutput) throws {
        let schemaConfiguration = configuration.output.schema
        let schemaDirectory = schemaConfiguration.directory
        fileOutput.createDirectory(at: schemaDirectory)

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
