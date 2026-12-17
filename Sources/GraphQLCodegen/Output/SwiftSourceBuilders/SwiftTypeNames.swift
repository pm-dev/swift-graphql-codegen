struct SwiftTypeNames: Sendable {
    var shadowed: Set<String> = []
    var passThroughScalars: Set<String> = []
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
            guard passThroughScalars.contains(name) else { return nil }
            return shadowed.contains(name) ? "Swift.\(name)" : name
        }
    }
}
