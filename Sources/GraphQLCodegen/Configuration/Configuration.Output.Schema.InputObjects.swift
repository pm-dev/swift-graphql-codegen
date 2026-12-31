extension Configuration.Output.Schema {
    /// Settings for generated input objects.
    public struct InputObjects: Sendable {
        /// Pass `immutable: false` to generate `var` properties in input structs.
        /// An `@oneOf` input always generates an enum.
        public static func inputObjects(
            immutable: Bool = true,
            conformances: [String] = ["Encodable", "Hashable", "Sendable"],
        ) -> InputObjects {
            InputObjects(
                immutable: immutable,
                conformances: conformances,
            )
        }

        public var immutable: Bool
        public var conformances: [String]
    }
}
