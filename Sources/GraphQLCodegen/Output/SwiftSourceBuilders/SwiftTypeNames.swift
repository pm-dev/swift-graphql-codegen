struct SwiftTypeNames: Sendable {
    var fragmentAliases: [SwiftTypeIdentifier: String] = [:]
    var shadowed: Set<String> = []
    var passThroughScalars: [String: String] = [:]
    var integerType: Configuration.Output.Schema.Scalars.IntegerType = .int

    func shadowing(_ names: some Sequence<String>) -> Self {
        var types = self
        types.shadowed.formUnion(names)
        return types
    }

    subscript(type: StandardLibraryType) -> String {
        let name = type.rawValue
        return shadowed.contains(name) ? qualifiedName(name, in: type.module) : name
    }

    func fragmentType(_ name: String) -> String {
        let type = SwiftTypeIdentifier(capitalizing: name)
        return fragmentAliases[type] ?? type.source
    }

    func qualifiedName(_ name: String) -> String {
        guard let type = StandardLibraryType(rawValue: name) else { return name }
        return self[type]
    }

    func qualifiedName(_ name: String, in module: String) -> String {
        shadowed.contains(module) ? "\(module)::\(name)" : "\(module).\(name)"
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
            if spelling.hasPrefix("Swift::") { return spelling }
            return qualifiedName(name, in: "Swift")
        }
    }
}

extension SwiftTypeNames {
    static func availableAlias(_ preferred: String, avoiding reservedNames: Set<String>) -> String {
        var alias = preferred
        while reservedNames.contains(alias) { alias.append("_") }
        return alias
    }

    static func resolveFragmentAliases(
        for shadowedFragments: Set<SwiftTypeIdentifier>,
        reserving reservedNames: Set<String>
    ) -> [SwiftTypeIdentifier: String] {
        var aliases: [SwiftTypeIdentifier: String] = [:]
        for fragment in shadowedFragments {
            aliases[fragment] = availableAlias("__\(fragment.unescaped)Fragment", avoiding: reservedNames)
        }
        return aliases
    }
}
