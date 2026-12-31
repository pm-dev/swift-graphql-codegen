extension Configuration.Output.Support.HTTPSupport {
    /// How requests identify documents stored on the server.
    public enum PersistedOperations: Sendable {
        /// Requires a server that supports automatic persisted queries (APQ).
        /// Queries and mutations send the document hash first. If the server reports a cache miss,
        /// the generated URLSession helper retries with the full document and hash.
        /// Subscriptions always send the full document.
        case automatic(operationIdentifierGeneration: OperationIdentifierGeneration = .runtime)

        /// Send an identifier registered with the server. Export the manifest separately
        /// with `Codegen.generatePersistedOperationManifestFile(at:)` and publish it before deployment.
        /// If your server also accepts full documents, set `allowUnregisteredOperations` to `true`.
        /// You can then pass `useRegisteredOperation: false` when you create a request.
        case registered(
            allowUnregisteredOperations: Bool = false,
            operationIdentifierGeneration: OperationIdentifierGeneration = .runtime,
        )

        /// Controls when generated operations compute their SHA-256 identifiers.
        public enum OperationIdentifierGeneration: String, Sendable {
            /// Keep the document and hash its UTF-8 bytes once on first use with CryptoKit.
            case runtime

            /// Embed the hash in generated Swift. The client needs no CryptoKit or runtime hashing.
            /// Registered-only operations also omit the document.
            case codegen
        }
    }
}
