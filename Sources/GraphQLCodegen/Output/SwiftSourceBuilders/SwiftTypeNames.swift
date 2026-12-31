struct SwiftTypeNames: Sendable {
    var fragmentAliases: [SwiftTypeIdentifier: String] = [:]
    // Descending into a nested type should only copy local names.
    var topLevel: Set<String> = []
    var nested: Set<String> = []
    var directScalars: [String: Configuration.Output.Schema.Scalars.Scalar] = [:]
    var integerType: Configuration.Output.Schema.Scalars.IntegerType = .int

    func isUnqualifiedScalar(_ name: String) -> Bool {
        directScalars[name]?.representation(for: name) == .unqualified
    }

    func isShadowed(_ name: String) -> Bool {
        nested.contains(name) || topLevel.contains(name)
    }

    func shadowing(_ names: some Sequence<String>) -> Self {
        var types = self
        types.nested.formUnion(names)
        return types
    }

    subscript(type: StandardLibraryType) -> String {
        let name = type.rawValue
        return isShadowed(name) ? qualifiedName(name, in: type.module) : name
    }

    func qualifiedName(_ name: String) -> String {
        guard let type = StandardLibraryType(rawValue: name) else { return name }
        return self[type]
    }

    func qualifiedName(_ name: String, in module: String) -> String {
        isShadowed(module) ? "\(module)::\(name)" : "\(module).\(name)"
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
        default:
            guard let scalar = directScalars[name], scalar.representation(for: name) == .qualified else { return nil }
            return scalar.qualifiedTypeName(using: self)
        }
    }
}

extension SwiftTypeNames {
    static func availableAlias(_ preferred: String, avoiding isReserved: (String) -> Bool) -> String {
        var alias = preferred
        while isReserved(alias) { alias.append("_") }
        return alias
    }

    static func resolveFragmentAliases(
        for shadowedFragments: Set<SwiftTypeIdentifier>,
        reserving reservedNames: Set<String>,
    ) -> [SwiftTypeIdentifier: String] {
        var aliases: [SwiftTypeIdentifier: String] = [:]
        for fragment in shadowedFragments {
            aliases[fragment] = availableAlias("__\(fragment.unescaped)Fragment", avoiding: reservedNames.contains)
        }
        return aliases
    }
}
