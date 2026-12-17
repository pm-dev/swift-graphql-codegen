struct GraphQLHasDefaultWriter: SupportOutput {
    let configuration: Configuration

    let topLevelTypeNames = [SwiftTypeIdentifier(swiftName: "GraphQLHasDefault")]

    var source: String {
        """
        \(accessLevel)enum GraphQLHasDefault<T> {
            case useDefault
            case value(T)
        }

        extension GraphQLHasDefault: \(types[.equatable]) where T: \(types[.equatable]) {}
        extension GraphQLHasDefault: \(types[.hashable]) where T: \(types[.hashable]) {}
        extension GraphQLHasDefault: \(types[.sendable]) where T: \(types[.sendable]) {}

        extension GraphQLHasDefault: \(types[.encodable]) where T: \(types[.encodable]) {
            \(accessLevel)func encode(to encoder: \(types[.encoder])) throws {
                switch self {
                case .useDefault:
                    throw \(types[.encodingError]).invalidValue(
                        self,
                        \(types[.encodingError]).Context(
                            codingPath: encoder.codingPath,
                            debugDescription: "GraphQLHasDefault.useDefault must be encoded from a keyed container."
                        )
                    )
                case .value(let value):
                    var container = encoder.singleValueContainer()
                    try container.encode(value)
                }
            }
        }

        extension \(types[.keyedEncodingContainer]) {
            \(accessLevel)mutating func encode<T>(
                _ value: GraphQLHasDefault<T>,
                forKey key: Key
            ) throws where T: \(types[.encodable]) {
                switch value {
                case .useDefault: break
                case .value(let value): try encode(value, forKey: key)
                }
            }
        }

        extension GraphQLHasDefault: \(types[.decodable]) where T: \(types[.decodable]) {
            \(accessLevel)init(from decoder: \(types[.decoder])) throws {
                self = .value(try decoder.singleValueContainer().decode(T.self))
            }
        }

        extension \(types[.keyedDecodingContainer]) {
            \(accessLevel)func decode<T>(
                _ type: GraphQLHasDefault<T>.Type,
                forKey key: Key
            ) throws -> GraphQLHasDefault<T> where T: \(types[.decodable]) {
                guard contains(key) else { return .useDefault }
                return .value(try decode(T.self, forKey: key))
            }
        }
        """
    }
}
