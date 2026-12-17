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

        extension GraphQLNullable: \(types[.decodable]) where T: \(types[.decodable]) {
            \(accessLevel)init(from decoder: \(types[.decoder])) throws {
                let container = try decoder.singleValueContainer()
                self = container.decodeNil() ? .null : .value(try container.decode(T.self))
            }
        }

        extension \(types[.keyedDecodingContainer]) {
            \(accessLevel)func decodeIfPresent<T>(
                _ type: GraphQLNullable<T>.Type,
                forKey key: Key
            ) throws -> GraphQLNullable<T>? where T: \(types[.decodable]) {
                guard contains(key) else { return nil }
                return try decode(type, forKey: key)
            }
        }
        """
    }
}
