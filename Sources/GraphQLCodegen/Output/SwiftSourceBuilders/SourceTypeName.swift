indirect enum SourceTypeName {
    case name(String)
    case optional(SourceTypeName)
    case list(SourceTypeName)
}

extension SourceTypeName {
    var namedType: String {
        switch self {
        case .name(let name): name
        case .optional(let inner), .list(let inner): inner.namedType
        }
    }

    var required: SourceTypeName {
        switch self {
        case .optional(let inner): inner
        case .list, .name: self
        }
    }

    var usesNullableWrapper: Bool {
        switch self {
        case .optional: true
        case .name: false
        case .list(let inner): inner.usesNullableWrapper
        }
    }

    func formatted(qualifiedBySelf: Bool = false) -> String {
        switch self {
        case .name(let name): qualifiedBySelf ? "Self.\(name)" : name
        case .optional(let inner): "\(inner.formatted(qualifiedBySelf: qualifiedBySelf))?"
        case .list(let inner): "[\(inner.formatted(qualifiedBySelf: qualifiedBySelf))]"
        }
    }

    func inputTypeName(using types: SwiftTypeNames, hasDefaultValue: Bool) -> String {
        let type = inputValueType(using: types)
        if case .optional = self { return type + "?" }
        return hasDefaultValue ? "GraphQLHasDefault<\(type)>" : type
    }

    func inputDefaultValue(_ defaultValue: String?) -> String? {
        switch self {
        case .optional:
            guard let defaultValue else { return "nil" }
            return "nil \(SwiftSource(value: defaultValue).blockComment)"
        case .list, .name:
            guard let defaultValue else { return nil }
            return ".useDefault \(SwiftSource(value: defaultValue).blockComment)"
        }
    }

    /// Only keyed inputs can be omitted. Every list position has a value, possibly null.
    private func inputValueType(using types: SwiftTypeNames) -> String {
        switch self {
        case .name(let name): types.nativeType(for: name) ?? SwiftTypeIdentifier(swiftName: name).source
        case .optional(let inner): "GraphQLNullable<\(inner.inputValueType(using: types))>"
        case .list(let inner): "[\(inner.inputValueType(using: types))]"
        }
    }
}
