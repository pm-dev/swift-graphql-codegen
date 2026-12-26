extension Configuration.Output.Documents {
    /// Options controlling generated Swift structs for operation definitions contained in `.graphql` documents.
    public struct Operations: Sendable {
        /// Call this function to create a new `Operations` instance.
        ///
        /// - Parameters:
        ///   - immutableExtensions: Pass `true` to make the extensions property of generated operations
        ///   use `let`. Pass false to make the property a `var`.
        ///   - immutableVariables: Pass `true` to make the variables property of generated operations
        ///   use `let`. Pass false to make the property a `var`.
        ///   - minifyDocument: By default, generated documents preserve source formatting. Set this to
        ///   `true` to remove descriptions and ignored characters, reducing the size of full-document requests.
        ///   Minification puts more text on the same line, making merge conflicts more likely in checked-in
        ///   Swift files. It saves less bandwidth with automatic persisted queries (APQ) because cache hits
        ///   send only the hash. Changing the document text also changes its persisted operation identifier.
        ///   - conformances: A list of protocols each generated operation will conform to.
        ///   - variables: Options controlling generated code for the variables struct.
        ///   - responseData: Options controlling generated code for the response "Data" struct.
        /// - Returns: A new `Operations` instance to be passed to the `Documents.documents` factory function.
        public static func operations(
            immutableExtensions: Bool = true,
            immutableVariables: Bool = true,
            minifyDocument: Bool = false,
            conformances: [String] = [],
            variables: Variables = .variables(),
            responseData: ResponseData = .responseData(),
        ) -> Operations {
            Operations(
                immutableExtensions: immutableExtensions,
                immutableVariables: immutableVariables,
                minifyDocument: minifyDocument,
                conformances: conformances,
                variables: variables,
                responseData: responseData,
            )
        }

        public var immutableExtensions: Bool
        public var immutableVariables: Bool
        public var minifyDocument: Bool
        public var conformances: [String]
        public var variables: Variables
        public var responseData: ResponseData
    }
}
