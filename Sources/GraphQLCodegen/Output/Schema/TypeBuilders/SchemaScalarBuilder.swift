struct SchemaScalarBuilder: SwiftTypeBuildable {
    let scalar: Schema.Scalar

    func aliasTarget(in output: Configuration.Output) -> String {
        let name = scalar.ast.name
        let mapping = output.schema.scalars.scalarMapping[name]
        if let mapping, mapping.typeName == name, let module = mapping.module {
            // The alias would otherwise refer to itself, even for an import without a prefix.
            return output.typeNames.qualifiedName(name, in: module.name)
        }
        return mapping?.qualifiedTypeName(using: output.typeNames) ?? output.typeNames[.string]
    }

    func build(configuration: Configuration) -> [String] {
        var lines: [String] = []
        if let description = scalar.ast.description {
            for line in description.components(separatedBy: .newlines) {
                lines.append("/// \(line)")
            }
        }
        if let specifiedByURL = scalar.ast.specifiedByURL {
            for line in "@specifiedBy \(specifiedByURL)".components(separatedBy: .newlines) {
                lines.append("/// \(line)")
            }
        }
        let isPublic = configuration.output.schema.accessLevel == .public
        let typeName = SwiftTypeIdentifier(swiftName: scalar.ast.name).source
        let mappedType = aliasTarget(in: configuration.output)
        lines.append("\(isPublic ? "public " : "")typealias \(typeName) = \(mappedType)")
        return lines
    }
}
