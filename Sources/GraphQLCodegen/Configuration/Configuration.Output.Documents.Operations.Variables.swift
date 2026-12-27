extension Configuration.Output.Documents.Operations {
    /// Options controlling generated code for an operation's "Variables" struct.
    public struct Variables: Sendable {
        /// Call this function to create a new `Variables` instance.
        ///
        /// - Parameter conformances: Protocols for the immutable `Variables` struct.
        /// - Returns: A new `Variables` instance to be passed to the `Operations.operations` factory function.
        public static func variables(conformances: [String] = ["Encodable", "Sendable"]) -> Variables {
            Variables(conformances: conformances)
        }

        public var conformances: [String]
    }
}
