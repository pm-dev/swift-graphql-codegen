extension Configuration.Output {
    /// Options for the `.graphql.swift` file generated for each GraphQL document.
    ///
    /// Operations and input objects have initializers for building requests. Decode response
    /// models from JSON. By default, read named fragments through projections such as `hero.fragment(.details)`.
    public struct Documents: Sendable {
        /// Controls how operations and fragments appear in Swift.
        ///
        /// - Parameters:
        ///   - directory: Where generated document files will be located. Obsolete files ending in `.graphql.swift`
        ///     are removed from document output directories while other files are preserved.
        ///   - header: An optional string to include at the top of generated document files.
        ///   - importedModules: Module names to import, without the `import` keyword.
        ///   - operations: Settings for operation types and their variables.
        ///   - fragmentMode: How to expose fields selected by named fragments. Defaults to `.masked`.
        ///   - modelConformances: Additional protocols for immutable response and named fragment models.
        ///     All models conform to `Decodable`. The default adds `Encodable`, `Sendable` and `Hashable`.
        ///     Keep `Sendable` for HTTP support and `Encodable` to save decoded models.
        ///   - accessLevel: Visibility of operation and fragment types.
        public static func documents(
            directory: DocumentOutputLocation = .definition,
            header: String? = "// @generated",
            importedModules: [String] = [],
            operations: Operations = .operations(),
            fragmentMode: FragmentMode = .masked,
            modelConformances: [String] = ["Encodable", "Sendable", "Hashable"],
            accessLevel: AccessLevel = .internal,
        ) -> Documents {
            Documents(
                directory: directory,
                header: header,
                importedModules: importedModules,
                operations: operations,
                fragmentMode: fragmentMode,
                modelConformances: modelConformances,
                accessLevel: accessLevel,
            )
        }

        public var directory: DocumentOutputLocation
        public var header: String?
        public var importedModules: [String]
        public var operations: Operations

        /// How to expose fields selected by named fragments. Defaults to `.masked`.
        public var fragmentMode: FragmentMode

        /// Protocols shared by response and fragment models in addition to `Decodable`.
        public var modelConformances: [String]

        public var accessLevel: AccessLevel
    }
}
