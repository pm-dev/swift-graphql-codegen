struct SchemaScalarBuilder: SwiftTypeBuildable {
    let scalar: Schema.Scalar

    func aliasTarget(in output: Configuration.Output) -> String {
        let name = scalar.ast.name
        return output.schema.scalars.scalarMapping[name]?.qualifiedTypeName(for: name, using: output.typeNames) ?? "String"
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
