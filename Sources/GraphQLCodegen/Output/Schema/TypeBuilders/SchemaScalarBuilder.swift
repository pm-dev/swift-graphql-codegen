struct SchemaScalarBuilder: SwiftTypeBuildable {
    let scalar: Schema.Scalar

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
        let mapping = configuration.output.schema.scalars.scalarMapping[scalar.ast.name]
        let mappedType = mapping?.aliasTarget(for: scalar.ast.name) ?? configuration.output.typeNames[.string]
        lines.append("\(isPublic ? "public " : "")typealias \(typeName) = \(mappedType)")
        return lines
    }
}
