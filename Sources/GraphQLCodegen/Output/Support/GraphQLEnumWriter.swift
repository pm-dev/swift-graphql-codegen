struct GraphQLEnumWriter: SupportOutput {
    let configuration: Configuration

    let topLevelTypeNames = [SwiftTypeIdentifier(swiftName: "GraphQLEnum")]

    var source: String {
        """
        \(accessLevel)enum GraphQLEnum<T>: \(types["Decodable"]), \(types["Hashable"]), \(types["Sendable"]) where T: \(types["Hashable"]) & \(types["RawRepresentable"]) & \(types["Sendable"]), T.RawValue == String {
            case known(T)
            case unknown(String)

            \(accessLevel)init(from decoder: \(types["Decoder"])) throws {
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
