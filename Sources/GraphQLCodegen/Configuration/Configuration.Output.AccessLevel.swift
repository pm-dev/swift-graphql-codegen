extension Configuration.Output {
    /// Visibility of generated Swift declarations.
    public enum AccessLevel: String, Sendable {
        /// Visible only within the module.
        case `internal`

        /// Visible to anyone who imports the module.
        case `public`
    }
}
