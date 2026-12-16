struct AnyEncodableWriter: SupportOutput {
    let configuration: Configuration

    let topLevelTypeNames = [SwiftTypeIdentifier(swiftName: "AnyEncodable")]

    var source: String {
        """
        \(accessLevel)struct AnyEncodable: \(types[.encodable]), \(types[.sendable]) {
            private let encoder: @Sendable (\(types[.encoder])) throws -> \(types[.void])
            \(accessLevel)init<T: \(types[.encodable]) & \(types[.sendable])>(_ value: T) {
                self.encoder = { encoder in
                    var container = encoder.singleValueContainer()
                    try container.encode(value)
                }
            }
            \(accessLevel)init?<T: \(types[.encodable]) & \(types[.sendable])>(_ value: T?) {
                guard let value else { return nil }
                self.init(value)
            }
            \(accessLevel)func encode(to encoder: \(types[.encoder])) throws {
                try self.encoder(encoder)
            }
        }
        """
    }
}
