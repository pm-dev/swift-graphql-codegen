struct GraphQLErrorWriter: SupportOutput {
    let configuration: Configuration

    let topLevelTypeNames = [SwiftTypeIdentifier(swiftName: "GraphQLError")]

    var source: String {
        """
        /// https://spec.graphql.org/September2025/#sec-Errors
        \(accessLevel)struct GraphQLError: \(types["Decodable"]), \(types["Sendable"]) {
            \(accessLevel)struct Location: \(types["Decodable"]), \(types["Sendable"]) {
                \(accessLevel)let line: Int
                \(accessLevel)let column: Int
            }

            \(accessLevel)enum PathSegment: \(types["Decodable"]), \(types["Sendable"]) {
                case listIndex(Int)
                case field(String)

                \(accessLevel)init(from decoder: \(types["Decoder"])) throws {
                    let container = try decoder.singleValueContainer()
                    if let stringValue = try? container.decode(String.self) {
                        self = .field(stringValue)
                    } else if let intValue = try? container.decode(Int.self), intValue >= 0 {
                        self = .listIndex(intValue)
                    } else {
                        throw \(types["DecodingError"]).dataCorruptedError(
                            in: container,
                            debugDescription: \"\"\"
                            Path segments that represent fields should be strings, and path segments that represent list indices should be non-negative integers.
                            https://spec.graphql.org/September2025/#sec-Response-Position
                            \"\"\"
                        )
                    }
                }
            }

            \(accessLevel)let message: String
            \(accessLevel)let locations: [Location]?
            \(accessLevel)let path: [PathSegment]?
            \(accessLevel)let extensions: [String: JSONValue]?
        }
        """
    }
}
