extension Configuration.Output {
    /// Visibility of generated Swift declarations.
    public enum AccessLevel: String, Sendable {
        /// Visible within the containing module.
        case `internal`

        /// Visible to other modules that import the containing module.
        case `public`
    }
}
