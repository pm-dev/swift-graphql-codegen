struct GraphQLNullableWriter: SupportOutput {
    let configuration: Configuration
    let requiresIndirectNullable: Bool

    let topLevelTypeNames = [SwiftTypeIdentifier(swiftName: "GraphQLNullable")]

    var source: String {
        let indirectCase = requiresIndirectNullable ? "indirect " : ""
        return """
        \(accessLevel)enum GraphQLNullable<T>: \(types[.encodable]), \(types[.hashable]), \(types[.sendable]) where T: \(types[.encodable]) & \(types[.hashable]) & \(types[.sendable]) {
            case null
            \(indirectCase)case value(T)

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
