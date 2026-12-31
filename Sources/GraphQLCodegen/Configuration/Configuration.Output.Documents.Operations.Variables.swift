extension Configuration.Output.Documents.Operations {
    /// Settings for the operation’s immutable `Variables` struct.
    public struct Variables: Sendable {
        /// HTTP operations with variables require `Encodable` and `Sendable`.
        public static func variables(conformances: [String] = ["Encodable", "Sendable"]) -> Variables {
            Variables(conformances: conformances)
        }

        public var conformances: [String]
    }
}
