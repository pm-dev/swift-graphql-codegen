struct GraphQLNullableWriter: SupportOutput {
    let configuration: Configuration
    let requiresIndirectNullable: Bool

    let topLevelTypeNames = [SwiftTypeIdentifier(swiftName: "GraphQLNullable")]

    var source: String {
        let indirectCase = requiresIndirectNullable ? "indirect " : ""
        return """
        \(accessLevel)enum GraphQLNullable<T> {
            case null
            \(indirectCase)case value(T)
        }

        extension GraphQLNullable: \(types[.equatable]) where T: \(types[.equatable]) {}
        extension GraphQLNullable: \(types[.hashable]) where T: \(types[.hashable]) {}
        extension GraphQLNullable: \(types[.sendable]) where T: \(types[.sendable]) {}

        extension GraphQLNullable: \(types[.encodable]) where T: \(types[.encodable]) {
            \(accessLevel)func encode(to encoder: \(types[.encoder])) throws {
                var container = encoder.singleValueContainer()
                switch self {
                case .null: try container.encodeNil()
                case .value(let t): try container.encode(t)
                }
            }
        }
        """
    }
}
