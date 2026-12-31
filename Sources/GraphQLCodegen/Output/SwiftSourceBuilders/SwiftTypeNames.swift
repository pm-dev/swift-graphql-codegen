struct SwiftTypeNames: Sendable {
    var fragmentAliases: [SwiftTypeIdentifier: String] = [:]
    // Descending into a nested type should only copy local names.
    let topLevel: Set<String>
    var nested: Set<String> = []
    var schemaTypes: Set<String> = []
    var scalarPlans: [String: ScalarPlan] = [:]
    var fragmentScalarRoots: [SwiftTypeIdentifier: Set<String>] = [:]
    var canUseSchema = true
    let integerType: Configuration.Output.Schema.Scalars.IntegerType

    /// Properties hide metatypes in decoder expressions, but leave typealiases usable.
    private var properties: Set<String> = []

    init(topLevel: Set<String> = [], integerType: Configuration.Output.Schema.Scalars.IntegerType = .int) {
        self.topLevel = topLevel
        self.integerType = integerType
    }

    func isShadowed(_ name: String) -> Bool {
        nested.contains(name) || topLevel.contains(name) || properties.contains(name)
    }

    func shadowing(_ names: some Sequence<String>) -> Self {
        var types = self
        types.properties.formUnion(names)
        return types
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

    func directScalar(for name: String, shadowed: Bool) -> ScalarPlan? {
        if canUseSchema, !shadowed, schemaTypes.contains(name) { return nil }
        guard let plan = scalarPlans[name], plan.directReference != nil else { return nil }
        return plan
    }

    func nativeType(for name: String) -> String? {
        switch name {
        case "Boolean": return self[.bool]
        case "Float": return self[.double]
        case "Int": return integerType == .int32 ? self[.int32] : self[.int]
        case "String": return self[.string]
        default:
            let target = directScalar(for: name, shadowed: nested.contains(name))?.directReference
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
