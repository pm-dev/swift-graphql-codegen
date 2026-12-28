import Foundation

extension Configuration.Output {
    /// Options for the types shared by operations in `Support.swift`.
    ///
    /// When a field or fragment depends on a variable in `@include` or `@skip`, codegen
    /// generates a decoding context even when HTTP support is disabled. Custom decoders
    /// pass the operation’s `responseDecodingContext` in `userInfo[.graphQLResponseDecodingContext]`.
    public struct Support: Sendable {
        /// Call this function to create a new `Support` instance.
        ///
        /// - Parameters:
        ///   - directory: The directory containing the generated `Support.swift` file.
        ///   - header: An optional string to include at the top of `Support.swift`.
        ///   - accessLevel: The `AccessLevel` for the generated support code.
        ///   - HTTPSupport: Options controlling support code generated for HTTP requests to GraphQL servers.
        ///   Passing `nil` excludes HTTP support from `Support.swift`.
        /// - Returns: A new `Support` instance to be passed to the `Output.output` factory function.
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
