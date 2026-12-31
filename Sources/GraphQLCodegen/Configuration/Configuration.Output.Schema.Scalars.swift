extension Configuration.Output.Schema {
    /// Swift types for GraphQL scalars.
    public struct Scalars: Sendable {
        /// The Swift representation of the built-in GraphQL `Int` scalar.
        public enum IntegerType: String, Sendable {
            /// Use Swift's native integer type.
            case int

            /// Restrict values to GraphQL's signed 32-bit range.
            case int32
        }

        /// Map custom scalar names to Swift types. Unmapped custom scalars default to `String`.
        /// Use `integerType` to choose the representation of GraphQL `Int` inputs and results.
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
