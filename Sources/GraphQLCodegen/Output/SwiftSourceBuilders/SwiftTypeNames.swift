struct SwiftTypeNames: Sendable {
    var schemaTypeNames: Set<SwiftTypeIdentifier> = []
    var documentTypeNames: Set<SwiftTypeIdentifier> = []
    var passThroughScalars: [String: String] = [:]
    var integerType: Configuration.Output.Schema.Scalars.IntegerType = .int

    func isShadowed(_ name: String) -> Bool {
        let identifier = SwiftTypeIdentifier(swiftName: name)
        return schemaTypeNames.contains(identifier) || documentTypeNames.contains(identifier)
    }

    subscript(type: StandardLibraryType) -> String {
        let name = type.rawValue
        return isShadowed(name) ? qualifiedName(name, in: type.module) : name
    }

    func qualifiedName(_ name: String, in module: String) -> String {
        isShadowed(module) ? "\(module)::\(name)" : "\(module).\(name)"
    }

    func conformance(_ name: String) -> String {
        if name == "@unchecked Sendable" { return "@unchecked \(self[.sendable])" }
        guard let type = StandardLibraryType(rawValue: name) else { return name }
        return self[type]
    }

    func nativeType(for name: String) -> String? {
        switch name {
        case "Boolean": return self[.bool]
        case "Float": return self[.double]
        case "Int": return integerType == .int32 ? self[.int32] : self[.int]
        case "String": return self[.string]
        case "ID": return name
        default:
            guard let spelling = passThroughScalars[name] else { return nil }
            if spelling == name, !isShadowed(name) { return name }
            if spelling.hasPrefix("Swift::") { return spelling }
            return qualifiedName(name, in: "Swift")
        }
    }
}
