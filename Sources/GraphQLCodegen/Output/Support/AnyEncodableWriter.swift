struct AnyEncodableWriter: SupportOutput {
    let configuration: Configuration

    let topLevelTypeNames = [SwiftTypeIdentifier(swiftName: "AnyEncodable")]

    var source: String {
        """
        \(accessLevel)struct AnyEncodable: \(types["Encodable"]), \(types["Sendable"]) {
            private let encoder: @Sendable (\(types["Encoder"])) throws -> \(types["Void"])
            \(accessLevel)init<T: \(types["Encodable"]) & \(types["Sendable"])>(_ value: T) {
                self.encoder = { encoder in
                    var container = encoder.singleValueContainer()
                    try container.encode(value)
                }
            }
            \(accessLevel)init?<T: \(types["Encodable"]) & \(types["Sendable"])>(_ value: T?) {
                guard let value else { return nil }
                self.init(value)
            }
            \(accessLevel)func encode(to encoder: \(types["Encoder"])) throws {
                try self.encoder(encoder)
            }
        }
        """
    }
}
