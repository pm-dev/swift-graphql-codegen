struct SwiftTypeNames: Sendable {
    var fragmentAliases: [SwiftTypeIdentifier: String] = [:]
    var shadowed: Set<String> = []
    var passThroughScalars: [String: String] = [:]
    var integerType: Configuration.Output.Schema.Scalars.IntegerType = .int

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
    static func resolveFragmentAliases(
        in scopes: [SelectionSetScope],
        reserving declarations: [GeneratedTypeDeclaration]
    ) -> [SwiftTypeIdentifier: String] {
        var reservedNames = Set(declarations.map(\.name.unescaped))
        var shadowedFragments: Set<SwiftTypeIdentifier> = []
        for scope in scopes {
            for (key, selection) in scope.selectionSet {
                switch selection {
                case .field:
                    // A property can hide the alias in a decoder call even when it declares no nested type.
                    if key.hasPrefix("__") { reservedNames.insert(key) }
                case .fragmentSpread(let name, _):
                    reservedNames.insert(SelectionSetTypePlan.fragmentPropertyName(for: name))
                    let type = SwiftTypeIdentifier(capitalizing: name)
                    if scope.visibleTypes[type] != nil { shadowedFragments.insert(type) }
                }
            }
        }

        var aliases: [SwiftTypeIdentifier: String] = [:]
        for fragment in shadowedFragments {
            var alias = "__\(fragment.unescaped)Fragment"
            while reservedNames.contains(alias) { alias.append("_") }
            aliases[fragment] = alias
        }
        return aliases
    }
}
