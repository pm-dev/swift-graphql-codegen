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

    func formatted() -> String {
        switch self {
        case .name(let name): name
        case .optional(let inner): "\(inner.formatted())?"
        case .list(let inner): "[\(inner.formatted())]"
        }
    }

    func inputTypeName(using scalars: SwiftScalarNames, hasDefaultValue: Bool) -> String {
        let typeName = switch self {
        case .name(let name): scalars.nativeType(for: name) ?? SwiftTypeIdentifier(swiftName: name).source
        case .optional(let inner): "GraphQLNullable<\(inner.inputTypeName(using: scalars, hasDefaultValue: false))>?"
        case .list(let inner): "[\(inner.inputTypeName(using: scalars, hasDefaultValue: false))]"
        }
        guard hasDefaultValue else { return typeName }
        switch self {
        case .optional: return typeName
        case .list, .name: return "GraphQLHasDefault<\(typeName)>"
        }
    }

    func requiredInputTypeName(using scalars: SwiftScalarNames) -> String {
        switch self {
        case .optional(let inner): inner.inputTypeName(using: scalars, hasDefaultValue: false)
        case .list, .name: inputTypeName(using: scalars, hasDefaultValue: false)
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
