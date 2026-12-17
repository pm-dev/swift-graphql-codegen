struct SwiftTypeNames: Sendable {
    var shadowed: Set<String> = []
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
        SwiftConformanceName(source: name).rendered(using: self)
    }

    func nativeType(for name: String) -> String? {
        switch name {
        case "Boolean": return self[.bool]
        case "Float": return self[.double]
        case "Int": return integerType == .int32 ? self[.int32] : name
        case "String", "ID": return name
        default:
            guard let spelling = passThroughScalars[name] else { return nil }
            if spelling != name { return spelling }
            return shadowed.contains(name) ? "Swift.\(name)" : name
        }
    }
}
