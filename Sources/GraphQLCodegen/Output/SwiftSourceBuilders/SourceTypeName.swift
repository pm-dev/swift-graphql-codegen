indirect enum SourceTypeName {
    case name(String)
    case optional(SourceTypeName)
    case list(SourceTypeName)

    init?(nativeGraphQLScalarName name: String) {
        switch name {
        case "String": self = .name("String")
        case "Int": self = .name("Int")
        case "Float": self = .name("Double")
        case "Boolean": self = .name("Bool")
        case "ID": self = .name("ID")
        default: return nil
        }
    }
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

    func inputTypeName(hasDefaultValue: Bool) -> String {
        let typeName = switch self {
        case .name(let name): SwiftTypeIdentifier(swiftName: name).source
        case .optional(let inner): "GraphQLNullable<\(inner.inputTypeName(hasDefaultValue: false))>?"
        case .list(let inner): "[\(inner.inputTypeName(hasDefaultValue: false))]"
        }
        guard hasDefaultValue else { return typeName }
        switch self {
        case .optional: return typeName
        case .list, .name: return "GraphQLHasDefault<\(typeName)>"
        }
    }

    func requiredInputTypeName() -> String {
        switch self {
        case .optional(let inner): inner.inputTypeName(hasDefaultValue: false)
        case .list, .name: inputTypeName(hasDefaultValue: false)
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
