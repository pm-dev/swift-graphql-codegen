extension Configuration.Output {
    /// Options for the `.graphql.swift` file generated for each GraphQL document.
    ///
    /// Operations and input objects have initializers for building requests. Decode response
    /// models from JSON and read named fragments through projections such as `hero.fragment(.details)`.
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
        ///   - fragmentMasking: By default, fields selected only by a named fragment are available
        ///     through its projection. Direct selections keep their own conditions. Pass `false`
        ///     to expose merged fields directly on the enclosing model.
        ///   - modelConformances: Additional protocols for immutable response and named fragment models.
        ///     All models conform to `Decodable`. The default adds `Encodable`, `Sendable` and `Hashable`.
        ///     Keep `Sendable` for HTTP support and `Encodable` to save decoded models.
        ///   - accessLevel: The `AccessLevel` for the generated swift code representing operation and fragment types.
        /// - Returns: A new `Documents` instance to be passed to the `Output.output` factory function.
        public static func documents(
            directory: DocumentOutputLocation = .definition,
            header: String? = "// @generated",
            importedModules: [String] = [],
            operations: Operations = .operations(),
            fragmentMasking: Bool = true,
            modelConformances: [String] = ["Encodable", "Sendable", "Hashable"],
            accessLevel: AccessLevel = .internal,
        ) -> Documents {
            Documents(
                directory: directory,
                header: header,
                importedModules: importedModules,
                operations: operations,
                fragmentMasking: fragmentMasking,
                modelConformances: modelConformances,
                accessLevel: accessLevel,
            )
        }

        public var directory: DocumentOutputLocation
        public var header: String?
        public var importedModules: [String]
        public var operations: Operations

        /// Whether fields selected only by named fragments are hidden on the enclosing model. Defaults to `true`.
        public var fragmentMasking: Bool

        /// Protocols shared by response and fragment models in addition to `Decodable`.
        public var modelConformances: [String]

        public var accessLevel: AccessLevel
    }
}
