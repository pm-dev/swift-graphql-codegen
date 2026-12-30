extension Configuration.Output.Documents {
    /// Controls how named fragments appear in Swift. All modes send the same GraphQL document.
    public enum FragmentMode: String, Sendable {
        /// Expose fields selected only by a named fragment through its `fragment(_:)` projection.
        case masked

        /// Expose merged fields directly and keep `fragment(_:)` projections.
        case unmasked

        /// Expose merged fields directly and omit named fragment types and projections.
        case mergedOnly

        var generatesProjections: Bool { self != .mergedOnly }
    }
}
