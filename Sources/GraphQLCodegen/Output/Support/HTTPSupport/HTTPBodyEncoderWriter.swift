struct HTTPBodyEncoderWriter: SupportOutput {
    let configuration: Configuration
    let topLevelTypeNames = ["HTTPBodyEncoder", "JSONBodyEncoder"].map { SwiftTypeIdentifier(swiftName: $0) }

    var source: String {
        """
        \(accessLevel)protocol HTTPBodyEncoder {
            var contentType: \(types[.string]) { get }
            func encode(_ payload: GraphQLRequestPayload) throws -> \(types[.data])
        }

        \(accessLevel)struct JSONBodyEncoder: HTTPBodyEncoder {
            \(accessLevel)let contentType = "application/json"
            private let jsonEncoder: \(types[.jsonEncoder])

            \(accessLevel)init(jsonEncoder: \(types[.jsonEncoder]) = \(types[.jsonEncoder])()) {
                self.jsonEncoder = jsonEncoder
            }

            \(accessLevel)func encode(_ payload: GraphQLRequestPayload) throws -> \(types[.data]) {
                try jsonEncoder.encode(payload)
            }
        }
        """
    }
}
