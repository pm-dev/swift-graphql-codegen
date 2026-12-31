import Foundation

extension Configuration.Output {
    /// Options for the types shared by operations in `Support.swift`.
    ///
    /// When a field or fragment depends on a variable in `@include` or `@skip`, codegen
    /// generates a decoding context even when HTTP support is disabled. Custom decoders
    /// pass the operation’s `responseDecodingContext` in `userInfo[.graphQLResponseDecodingContext]`.
    public struct Support: Sendable {
        /// Writes `Support.swift` in the specified directory.
        /// Pass `HTTPSupport: nil` to use your own transport.
        public static func support(
            directory: URL,
            header: String? = "// @generated",
            accessLevel: AccessLevel = .internal,
            HTTPSupport: HTTPSupport? = .httpSupport(),
        ) -> Support {
            Support(
                directory: directory,
                header: header,
                accessLevel: accessLevel,
                HTTPSupport: HTTPSupport,
            )
        }

        public var directory: URL
        public var header: String?
        public var accessLevel: AccessLevel
        public var HTTPSupport: HTTPSupport?
    }
}
