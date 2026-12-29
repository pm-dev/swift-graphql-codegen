extension Configuration.Output {
    /// Options controlling generated code for your GraphQL documents. Each `.graphql` document
    /// will have a corresponding `.graphql.swift` file generated. Document files may contain any
    /// number of operation definitions and/or fragment definitions.
    public struct Documents: Sendable {
        /// Call this function to create a new `Documents` instance.
        ///
        /// - Parameters:
        ///   - directory: Where generated document files will be located. Obsolete files ending in `.graphql.swift`
        ///   are removed from document output directories while other files are preserved.
        ///   - header: An optional string to include at the top of generated document files.
        ///   - importedModules: A list of modules to import into generated document files.
        ///   Just include the module name, the "import" keyword will be added automatically.
        ///   - operations: Options controlling generated code for operation definitions (which exist inside documents).
        ///   - modelConformances: Additional protocols for all response and named fragment models.
        ///   These models always conform to `Decodable`. Include `Encodable` to enable persistence.
        ///   - accessLevel: The `AccessLevel` for the generated swift code representing operation and fragment types.
        /// - Returns: A new `Documents` instance to be passed to the `Output.output` factory function.
        public static func documents(
            directory: DocumentOutputLocation = .definition,
            header: String? = "// @generated",
            importedModules: [String] = [],
            operations: Operations = .operations(),
            modelConformances: [String] = ["Encodable", "Sendable", "Hashable"],
            accessLevel: AccessLevel = .internal,
        ) -> Documents {
            Documents(
                directory: directory,
                header: header,
                importedModules: importedModules,
                operations: operations,
                modelConformances: modelConformances,
                accessLevel: accessLevel,
            )
        }

        public var directory: DocumentOutputLocation
        public var header: String?
        public var importedModules: [String]
        public var operations: Operations
        public var modelConformances: [String]
        public var accessLevel: AccessLevel
    }
}
