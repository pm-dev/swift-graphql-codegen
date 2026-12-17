struct GraphQLEnumWriter: SupportOutput {
    let configuration: Configuration

    let topLevelTypeNames = [SwiftTypeIdentifier(swiftName: "GraphQLEnum")]

    var source: String {
        """
        \(accessLevel)enum GraphQLEnum<T>: \(types[.decodable]), \(types[.hashable]), \(types[.sendable]) where T: \(types[.hashable]) & \(types[.rawRepresentable]) & \(types[.sendable]), T.RawValue == String {
            case known(T)
            case unknown(String)

            \(accessLevel)init(from decoder: \(types[.decoder])) throws {
                let rawValue = try decoder.singleValueContainer().decode(String.self)
                if let value = T(rawValue: rawValue) {
                    self = .known(value)
                } else {
                    self = .unknown(rawValue)
                }
            }
        }
        """
    }
}
