extension Configuration.Output.Schema.Scalars.Scalar {
    /// A module imported by generated files that reference the mapped type.
    public struct Module: Sendable {
        /// Creates a module configuration for a generated scalar declaration.
        ///
        /// - Parameters:
        ///   - name: The name of the module to import.
        ///   - prefix: Whether to qualify the type name with the module name.
        public static func module(name: String, prefix: Bool = false) -> Module {
            Module(name: name, prefix: prefix)
        }

        public var name: String
        public var prefix: Bool
    }
}
