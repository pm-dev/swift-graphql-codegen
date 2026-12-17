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
        let typeName = switch self {
        case .name(let name): types.nativeType(for: name) ?? SwiftTypeIdentifier(swiftName: name).source
        case .optional(let inner): "GraphQLNullable<\(inner.inputTypeName(using: types, hasDefaultValue: false))>?"
        case .list(let inner): "[\(inner.inputTypeName(using: types, hasDefaultValue: false))]"
        }
        guard hasDefaultValue else { return typeName }
        switch self {
        case .optional: return typeName
        case .list, .name: return "GraphQLHasDefault<\(typeName)>"
        }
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
}
