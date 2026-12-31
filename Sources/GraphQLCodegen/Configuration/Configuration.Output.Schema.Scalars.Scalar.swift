extension Configuration.Output.Schema.Scalars {
    /// The Swift type and optional module used to represent a GraphQL scalar.
    public struct Scalar: Sendable {
        /// Creates a Swift type mapping for a GraphQL scalar.
        ///
        /// - Parameters:
        ///   - typeName: The Swift type used to represent this scalar. Qualify a shadowed name
        ///     explicitly, for example with `Swift.Double` or a module with `prefix: true`.
        ///   - module: The module to import wherever the mapped type is referenced.
        public static func scalar(typeName: String, module: Module? = nil) -> Scalar {
            Scalar(typeName: typeName, module: module)
        }

        public var typeName: String
        public var module: Module?
    }
}
