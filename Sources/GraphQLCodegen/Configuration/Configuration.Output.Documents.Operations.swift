extension Configuration.Output.Documents {
    /// Settings for generated operation types.
    public struct Operations: Sendable {
        /// Configures the document text and protocol conformances.
        ///
        /// - Parameters:
        ///   - minifyDocument: Remove descriptions and ignored characters from the document.
        ///     The default preserves source formatting. Changing the document changes its persisted identifier.
        ///   - conformances: Protocols for the operation itself. Configure its `Data` model
        ///     with `Documents.modelConformances`.
        ///   - variables: Options controlling generated code for the variables struct.
        public static func operations(
            minifyDocument: Bool = false,
            conformances: [String] = [],
            variables: Variables = .variables(),
        ) -> Operations {
            Operations(
                minifyDocument: minifyDocument,
                conformances: conformances,
                variables: variables,
            )
        }

        public var minifyDocument: Bool
        public var conformances: [String]
        public var variables: Variables
    }
}
