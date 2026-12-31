extension Configuration.Output.Support {
    /// Settings for HTTP requests and response decoding.
    ///
    /// Only operations that can run over HTTP contribute transport helpers.
    /// The default decoder applies directive variables and their operation defaults.
    public struct HTTPSupport: Sendable {
        /// Configures request methods, persistence and subscriptions.
        ///
        /// - Parameters:
        ///   - enableGETQueries: When enabled, queries and supported subscriptions default to GET
        ///     and accept `method: .post()`. Use `init(query:endpoint:...)` for GET-enabled queries.
        ///     Otherwise, queries use the same POST initializer as mutations, `init(operation:endpoint:...)`.
        ///   - persistedOperations: By default (`nil`), requests include the full operation document.
        ///     Choose `.automatic()` for servers that support automatic persisted queries or `.registered()`
        ///     for operations registered with the server.
        ///   - subscriptionSupport: Generate `URLSession.subscribe` for subscriptions over server-sent events.
        ///     The stream bounds line size, event size and the number of buffered results.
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
