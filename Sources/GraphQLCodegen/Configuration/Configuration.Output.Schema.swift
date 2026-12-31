import Foundation

extension Configuration.Output {
    /// Settings for the scalars, enums and input objects in `Schema.swift`.
    public struct Schema: Sendable {
        /// Writes `Schema.swift` in the specified directory. Supply module names without
        /// the `import` keyword. Pass `nil` for `header` to omit the file header.
        public static func schema(
            directory: URL,
            header: String? = "// @generated",
            importedModules: [String] = [],
            scalars: Scalars = .scalars(),
            enums: Enums = .enums(),
            inputObjects: InputObjects = .inputObjects(),
            accessLevel: AccessLevel = .internal,
        ) -> Schema {
            Schema(
                directory: directory,
                header: header,
                importedModules: importedModules,
                scalars: scalars,
                enums: enums,
                inputObjects: inputObjects,
                accessLevel: accessLevel,
            )
        }

        public var directory: URL
        public var header: String?
        public var importedModules: [String]
        public var scalars: Scalars
        public var enums: Enums
        public var inputObjects: InputObjects
        public var accessLevel: AccessLevel
    }
}
