struct SwiftTypeNames: Sendable {
    var fragmentAliases: [SwiftTypeIdentifier: String] = [:]
    // Descending into a nested type should only copy local names.
    let topLevel: Set<String>
    var nested: Set<String> = []
    let scalarRoots: [String: SwiftTypeIdentifier]
    let integerType: Configuration.Output.Schema.Scalars.IntegerType

    private let directScalars: [String: String]

    init(
        topLevel: Set<String> = [],
        directScalars: [String: Configuration.Output.Schema.Scalars.Scalar] = [:],
        integerType: Configuration.Output.Schema.Scalars.IntegerType = .int,
    ) {
        self.topLevel = topLevel
        self.directScalars = directScalars.mapValues { $0.reference() }
        self.scalarRoots = directScalars.compactMapValues(\.unqualifiedRoot)
        self.integerType = integerType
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
        return isShadowed(name) ? "\(type.module)::\(name)" : name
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
        default:
            let target = directScalars[name]
            return target == name ? nil : target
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
