extension Configuration.Output.Schema {
    /// Options controlling the code generated to represent scalar types.
    ///
    /// Configure custom Swift types with `scalarMapping`. Unmapped custom scalars default to `String`.
    public struct Scalars: Sendable {
        /// The Swift representation of the built-in GraphQL `Int` scalar.
        public enum IntegerType: String, Sendable {
            /// Use Swift's native integer type.
            case int

            /// Restrict values to GraphQL's signed 32-bit range.
            case int32
        }

        /// Call this function to create a new `Scalars` instance.
        ///
        /// - Parameters:
        ///   - scalarMapping: Swift type mappings keyed by custom GraphQL scalar name.
        ///   - integerType: The type for GraphQL `Int` inputs and responses. Defaults to Swift `Int`.
        /// - Returns: A new `Scalars` instance to be passed to the `Schema.schema` factory function.
        public static func scalars(
            scalarMapping: [String: Scalar] = [:],
            integerType: IntegerType = .int,
        ) -> Scalars {
            Scalars(
                scalarMapping: scalarMapping,
                integerType: integerType,
            )
        }

        public var scalarMapping: [String: Scalar]
        public var integerType: IntegerType
    }
}
