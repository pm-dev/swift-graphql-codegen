struct SwiftTypeNames: Sendable {
    var shadowed: Set<String> = []
    var schemaTypeNames: Set<SwiftTypeIdentifier> = []
    var passThroughScalars: [String: String] = [:]
    var integerType: Configuration.Output.Schema.Scalars.IntegerType = .int

    subscript(type: StandardLibraryType) -> String {
        let name = type.rawValue
        return shadowed.contains(name) ? "\(type.module).\(name)" : name
    }

    func qualifiedName(_ name: String) -> String {
        guard let type = StandardLibraryType(rawValue: name) else { return name }
        return self[type]
    }

    func conformance(_ name: String) -> String {
        name == "@unchecked Sendable" ? "@unchecked \(self[.sendable])" : qualifiedName(name)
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
            if spelling == name, !shadowed.contains(name) { return name }
            if shadowed.contains("Swift") { return "Swift::\(name)" }
            return spelling == name ? "Swift.\(name)" : spelling
        }
    }
}
