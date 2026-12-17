struct JSONValueWriter: SupportOutput {
    let configuration: Configuration

    let topLevelTypeNames = [SwiftTypeIdentifier(swiftName: "JSONValue")]

    var source: String {
        """
        \(accessLevel)enum JSONValue: \(types[.decodable]), \(types[.sendable]) {
            case map([\(types[.string]): JSONValue])
            case list([JSONValue])
            case null
            case string(\(types[.string]))
            case number(\(types[.double]))
            case boolean(\(types[.bool]))

            \(accessLevel)init(from decoder: \(types[.decoder])) throws {
                let container = try decoder.singleValueContainer()
                if container.decodeNil() {
                    self = .null
                } else if let stringValue = try? container.decode(\(types[.string]).self) {
                    self = .string(stringValue)
                } else if let doubleValue = try? container.decode(\(types[.double]).self) {
                    self = .number(doubleValue)
                } else if let boolValue = try? container.decode(\(types[.bool]).self) {
                    self = .boolean(boolValue)
                } else if let arrayValue = try? container.decode([JSONValue].self) {
                    self = .list(arrayValue)
                } else if let dictionaryValue = try? container.decode([\(types[.string]): JSONValue].self) {
                    self = .map(dictionaryValue)
                } else {
                    throw \(types[.decodingError]).dataCorruptedError(in: container, debugDescription: "Unsupported JSON value")
                }
            }
        }
        """
    }
}
