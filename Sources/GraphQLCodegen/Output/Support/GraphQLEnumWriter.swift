struct GraphQLEnumWriter: SupportOutput {
    let configuration: Configuration

    let topLevelTypeNames = [SwiftTypeIdentifier(swiftName: "GraphQLEnum")]

    var source: String {
        """
        \(accessLevel)enum GraphQLEnum<T> where T: \(types[.rawRepresentable]), T.RawValue == \(types[.string]) {
            case known(T)
            case unknown(\(types[.string]))
        }

        extension GraphQLEnum: \(types[.equatable]) where T: \(types[.equatable]) {}
        extension GraphQLEnum: \(types[.hashable]) where T: \(types[.hashable]) {}
        extension GraphQLEnum: \(types[.sendable]) where T: \(types[.sendable]) {}

        extension GraphQLEnum: \(types[.codable]) {
            \(accessLevel)init(from decoder: \(types[.decoder])) throws {
                let rawValue = try decoder.singleValueContainer().decode(\(types[.string]).self)
                if let value = T(rawValue: rawValue) {
                    self = .known(value)
                } else {
                    self = .unknown(rawValue)
                }
            }

            \(accessLevel)func encode(to encoder: \(types[.encoder])) throws {
                var container = encoder.singleValueContainer()
                switch self {
                case .known(let value): try container.encode(value.rawValue)
                case .unknown(let rawValue): try container.encode(rawValue)
                }
            }
        }
        """
    }
}
