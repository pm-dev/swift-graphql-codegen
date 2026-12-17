struct GraphQLErrorWriter: SupportOutput {
    let configuration: Configuration

    let topLevelTypeNames = [SwiftTypeIdentifier(swiftName: "GraphQLError")]

    var source: String {
        """
        /// https://spec.graphql.org/September2026/#sec-Errors
        \(accessLevel)struct GraphQLError: \(types[.decodable]), \(types[.sendable]) {
            \(accessLevel)struct Location: \(types[.decodable]), \(types[.sendable]) {
                \(accessLevel)let line: \(types[.int])
                \(accessLevel)let column: \(types[.int])
            }

            \(accessLevel)enum PathSegment: \(types[.decodable]), \(types[.sendable]) {
                case listIndex(\(types[.int]))
                case field(\(types[.string]))

                \(accessLevel)init(from decoder: \(types[.decoder])) throws {
                    let container = try decoder.singleValueContainer()
                    if let stringValue = try? container.decode(\(types[.string]).self) {
                        self = .field(stringValue)
                    } else if let intValue = try? container.decode(\(types[.int]).self), intValue >= 0 {
                        self = .listIndex(intValue)
                    } else {
                        throw \(types[.decodingError]).dataCorruptedError(
                            in: container,
                            debugDescription: \"\"\"
                            Path segments that represent fields should be strings, and path segments that represent list indices should be non-negative integers.
                            \"\"\"
                        )
                    }
                }
            }

            \(accessLevel)let message: \(types[.string])
            \(accessLevel)let locations: [Location]?
            \(accessLevel)let path: [PathSegment]?
            \(accessLevel)let extensions: [\(types[.string]): JSONValue]?
        }
        """
    }
}
