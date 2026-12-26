extension Configuration.Output.Documents {
    /// Options controlling generated Swift models for fragment definitions contained in `.graphql` documents.
    ///
    /// Named fragment spreads support `@include` and `@skip`, including spreads nested inside conditional
    /// selections. Every spread produces a read-only projection. Conditional projections are optional.
    public struct Fragments: Sendable {
        /// Call this function to create a new `Fragments` instance.
        ///
        /// - Parameters:
        ///   - immutable: Pass `true` to use `let` for stored fields in fragment values.
        ///   - conformances: Protocols for generated fragment models.
        /// - Returns: A new `Fragments` instance to be passed to the `Documents.documents` factory function.
        public static func fragments(
            immutable: Bool = false,
            conformances: [String] = ["Decodable", "Sendable", "Hashable"],
        ) -> Fragments {
            Fragments(
                immutable: immutable,
                conformances: conformances,
            )
        }

        public var immutable: Bool
        public var conformances: [String]
    }
}
