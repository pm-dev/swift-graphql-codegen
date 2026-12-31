import Foundation

extension Configuration {
    /// The schema and operation documents to read.
    public struct Input: Sendable {
        /// Searches each document directory recursively for `.graphql` files.
        /// The deprecation policy controls which schema members are available.
        public static func input(
            schemaSource: SchemaSource,
            documentDirectories: [URL],
            deprecationPolicy: DeprecationPolicy = .include,
        ) -> Input {
            Input(
                schemaSource: schemaSource,
                documentDirectories: documentDirectories,
                deprecationPolicy: deprecationPolicy,
            )
        }

        public var schemaSource: SchemaSource
        public var documentDirectories: [URL]
        public var deprecationPolicy: DeprecationPolicy
    }
}
