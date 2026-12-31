extension Configuration {
    /// Settings for generated Swift files.
    public struct Output: Sendable {
        /// Applies the same indentation to schema, document and support files.
        /// Only schema types used by the operations are generated.
        public static func output(
            indentation: Indentation = .spaces(4),
            schema: Schema,
            documents: Documents = .documents(),
            support: Support,
        ) -> Output {
            Output(
                indentation: indentation,
                schema: schema,
                documents: documents,
                support: support,
            )
        }

        var typeNames = SwiftTypeNames()

        public var indentation: Indentation
        public var schema: Schema
        public var documents: Documents
        public var support: Support

        var documentsCanUseSchema: Bool {
            documents.accessLevel == .internal || schema.accessLevel == .public
        }
    }
}
