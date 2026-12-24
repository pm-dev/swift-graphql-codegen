import Foundation

extension Configuration.Input {
    /// The method controlling how to ingest the GraphQL schema used in codegen.
    public enum SchemaSource: Sendable {
        /// Instructs codegen to obtain your GraphQL schema by introspecting a GraphQL endpoint.
        ///
        /// - Parameters:
        ///   - url: The URL of the GraphQL endpoint. The endpoint must enable and implement introspection from the
        ///   [September 2026 GraphQL specification](https://spec.graphql.org/September2026/#sec-Schema-Introspection).
        ///   Earlier introspection schemas are not supported.
        ///   - headers: Additional HTTP headers, such as authorization, to send to this endpoint.
        case introspectionEndpoint(
            url: URL,
            headers: [String: String] = [:],
        )

        /// Instructs codegen to load your GraphQL schema from a .json file on the local filesystem.
        /// The JSON can contain either the introspection query's `data` object (`{"__schema": ...}`) or the complete
        /// GraphQL response (`{"data": {"__schema": ...}}`).
        /// Export the September 2026 introspection schema with all deprecated members, including directives.
        /// Codegen applies the deprecation policy after loading the complete schema.
        case JSONSchemaFile(URL)

        /// Instructs codegen to load your GraphQL schema from a `.graphqls`, `.sdl`, or `.graphql` file on the
        /// local filesystem. Prefer `.graphqls` to distinguish schemas from executable `.graphql` documents.
        /// The file should be formatted in valid Schema Definition Language (SDL).
        case SDLSchemaFile(URL)
    }
}
