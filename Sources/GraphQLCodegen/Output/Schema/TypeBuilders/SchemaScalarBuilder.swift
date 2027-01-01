struct SchemaScalarBuilder: SwiftTypeBuildable {
    let scalar: Schema.Scalar
    let target: String?
    let importedModule: String?

    init(scalar: Schema.Scalar, output: Configuration.Output, documentNames: Set<String>) {
        self.scalar = scalar
        let name = scalar.ast.name
        guard let mapping = output.schema.scalars.scalarMapping[name] else {
            self.target = nil
            self.importedModule = nil
            return
        }
        let type = mapping.typeName
        if let module = mapping.module(for: name) {
            self.importedModule = module.name
            self.target = module.prefix || type == name ? "\(module.name)::\(type)" : type
        } else {
            self.target = type
            let root = String(type.prefix { $0 != "." && $0 != ":" })
            // A dotted path can also name a nested type in a generated fragment.
            let useDocumentImport = !documentNames.contains(root) || type.hasPrefix("\(root)::")
            let imported = output.schema.importedModules.contains(root)
                || (useDocumentImport && output.documents.importedModules.contains(root))
            self.importedModule = root != type && imported ? root : nil
        }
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
        let target = target ?? configuration.output.typeNames[.string]
        lines.append("\(isPublic ? "public " : "")typealias \(typeName) = \(target)")
        return lines
    }
}
