extension Configuration.Output.Schema {
    /// Settings for generated GraphQL enums.
    public struct Enums: Sendable {
        /// By default, Swift case names match the GraphQL values.
        /// Pass a case conversion to change the Swift spelling.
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
