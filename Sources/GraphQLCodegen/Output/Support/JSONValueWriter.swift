struct JSONValueWriter: SupportOutput {
    let configuration: Configuration

    let topLevelTypeNames = [SwiftTypeIdentifier(swiftName: "JSONValue")]

    var source: String {
        """
        \(accessLevel)enum JSONValue: \(types["Decodable"]), \(types["Sendable"]) {
            case map([String: JSONValue])
            case list([JSONValue])
            case null
            case string(String)
            case number(\(types["Double"]))
            case boolean(\(types["Bool"]))

            \(accessLevel)init(from decoder: \(types["Decoder"])) throws {
                let container = try decoder.singleValueContainer()
                if container.decodeNil() {
                    self = .null
                } else if let stringValue = try? container.decode(String.self) {
                    self = .string(stringValue)
                } else if let doubleValue = try? container.decode(\(types["Double"]).self) {
                    self = .number(doubleValue)
                } else if let boolValue = try? container.decode(\(types["Bool"]).self) {
                    self = .boolean(boolValue)
                } else if let arrayValue = try? container.decode([JSONValue].self) {
                    self = .list(arrayValue)
                } else if let dictionaryValue = try? container.decode([String: JSONValue].self) {
                    self = .map(dictionaryValue)
                } else {
                    throw \(types["DecodingError"]).dataCorruptedError(in: container, debugDescription: "Unsupported JSON value")
                }
            }
        }
        """
    }
}
