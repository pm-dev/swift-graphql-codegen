extension Configuration.Output.Documents {
    /// Options controlling generated Swift models for fragment definitions contained in `.graphql` documents.
    ///
    /// Named fragment spreads support `@include` and `@skip`, including spreads nested inside conditional
    /// selections. Every spread produces a read-only projection. Conditional projections are optional.
    public struct Fragments: Sendable {
        /// Call this function to create a new `Fragments` instance.
        ///
        /// - Parameters:
        ///   - conformances: Protocols for generated fragment models.
        /// - Returns: A new `Fragments` instance to be passed to the `Documents.documents` factory function.
        public static func fragments(
            conformances: [String] = ["Decodable", "Sendable", "Hashable"],
        ) -> Fragments {
            Fragments(conformances: conformances)
        }

        public var conformances: [String]
    }
}
