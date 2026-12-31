extension Configuration.Output.Schema {
    /// Settings for generated GraphQL enums.
    public struct Enums: Sendable {
        /// Swift case names match the GraphQL values by default. Use `caseConversion`
        /// to turn names like `NEW_HOPE` into `newHope`.
        public static func enums(
            conformances: [String] = ["Encodable", "Sendable"],
            caseConversion: CaseConversion? = nil,
        ) -> Enums {
            Enums(
                conformances: conformances,
                caseConversion: caseConversion,
            )
        }

        public var conformances: [String]
        public var caseConversion: CaseConversion?
    }
}
