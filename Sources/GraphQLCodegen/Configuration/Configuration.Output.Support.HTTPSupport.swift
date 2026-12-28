extension Configuration.Output.Support {
    /// Options controlling generated support for HTTP requests to GraphQL servers.
    ///
    /// This support ensures requests conform to the GraphQL over HTTP spec:
    /// https://graphql.github.io/graphql-over-http/draft/#sec-GraphQL-over-HTTP
    ///
    /// Only operations that can run over HTTP contribute to the generated API. For example,
    /// a mutation-only client always uses POST and has no GET encoder or method parameter.
    /// Without eligible operations, the generator omits HTTP support.
    ///
    /// The default decoder supplies the Boolean variables used by `@include` and `@skip`
    /// on fields and fragments, including defaults from the operation definition.
    public struct HTTPSupport: Sendable {
        /// Call this function to create a new `HTTPSupport` instance.
        ///
        /// - Parameters:
        ///   - enableGETQueries: When enabled, queries and supported subscriptions default to GET
        ///   and accept `method: .post()`. Use `init(query:endpoint:...)` for GET-enabled queries.
        ///   Otherwise, queries use the same POST initializer as mutations, `init(operation:endpoint:...)`.
        ///   - persistedOperations: By default (`nil`), requests include the full operation document.
        ///   Choose `.automatic()` for servers that support automatic persisted queries or `.registered()`
        ///   for operations registered with the server.
        ///   - subscriptionSupport: Pass `true` to enable support for subscription operations via GraphQL over Server-Sent Events:
        ///   https://github.com/enisdenjo/graphql-sse/blob/master/PROTOCOL.md#distinct-connections-mode. If your
        ///   graphql documents include one or more subscription operations, this will add a `subscribe` function to the generated URLSession
        ///   extension. The generated function bounds SSE lines, complete event payloads, and decoded results waiting for the consumer.
        ///   Subscription support requires version 26 or newer of macOS, iOS, tvOS, watchOS, or visionOS.
        /// - Returns: A new `HTTPSupport` instance to be passed to the `Support.support` factory function.
        public static func httpSupport(
            enableGETQueries: Bool = false,
            persistedOperations: PersistedOperations? = nil,
            subscriptionSupport: Bool = false,
        ) -> HTTPSupport {
            HTTPSupport(
                enableGETQueries: enableGETQueries,
                persistedOperations: persistedOperations,
                subscriptionSupport: subscriptionSupport,
            )
        }

        public var enableGETQueries: Bool
        public var persistedOperations: PersistedOperations?
        public var subscriptionSupport: Bool
    }
}
