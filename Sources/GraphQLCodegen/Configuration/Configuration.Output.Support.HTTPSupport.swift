extension Configuration.Output.Support {
    /// Settings for HTTP requests and response decoding.
    ///
    /// The available request methods depend on which operations your client can run.
    /// The default decoder uses the values of `@include` and `@skip` variables and applies
    /// any defaults you set in the operation.
    public struct HTTPSupport: Sendable {
        /// Configures request methods, persistence and subscriptions.
        ///
        /// - Parameters:
        ///   - enableGETQueries: Use GET by default for queries and subscriptions. Pass `method: .post()`
        ///     to send an individual request by POST. When GET is enabled, use the `query:` label
        ///     for queries. Otherwise, use `operation:` for both queries and mutations.
        ///   - persistedOperations: By default (`nil`), requests include the full operation document.
        ///     Choose `.automatic()` for servers that support automatic persisted queries or `.registered()`
        ///     for operations registered with the server.
        ///   - subscriptionSupport: Generate `URLSession.subscribe` for subscriptions over server-sent events.
        ///     The client limits line and event sizes as well as the number of results it buffers.
        ///     Requires version 26 or newer of macOS, iOS, tvOS, watchOS or visionOS.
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
