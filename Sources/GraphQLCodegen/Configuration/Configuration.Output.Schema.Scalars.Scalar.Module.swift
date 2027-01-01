extension Configuration.Output.Schema.Scalars.Scalar {
    /// A module imported by the generated `Schema.swift` file.
    public struct Module: Sendable {
        /// Creates a module configuration for a generated scalar declaration.
        ///
        /// - Parameters:
        ///   - name: The name of the module to import.
        ///   - prefix: Qualify the mapped type with its module. Supply a module-relative type
        ///     name such as `Date` for `Foundation`. Codegen always qualifies a same-name alias
        ///     target to avoid a self-reference. Fields still use the alias.
        public static func module(name: String, prefix: Bool = false) -> Module {
            Module(name: name, prefix: prefix)
        }

        public var name: String
        public var prefix: Bool
    }
}
