extension Configuration.Output.Documents.Operations {
    /// Options controlling generated code for the response "Data" struct.
    public struct ResponseData: Sendable {
        /// Call this function to create a new `ResponseData` instance.
        ///
        /// - Parameters:
        ///   - conformances: A list of protocols each generated `Data` struct will conform to.
        /// - Returns: A new `ResponseData` instance to be passed to the `Operations.operations` factory function.
        public static func responseData(
            conformances: [String] = ["Decodable", "Sendable", "Hashable"],
        ) -> ResponseData {
            ResponseData(conformances: conformances)
        }

        public var conformances: [String]
    }
}
