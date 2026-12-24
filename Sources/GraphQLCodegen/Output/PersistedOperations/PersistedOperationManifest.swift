public struct PersistedOperationManifest: Codable, Sendable {
    public struct Operation: Codable, Sendable {
        public let id: String
        public let body: String
        public let name: String?
        public let type: String
    }

    public let format: String
    public let version: Int
    public var operations: [Operation]

    init(documents: ResolvedDocuments) {
        self.format = "apollo-persisted-query-manifest"
        self.version = 1
        self.operations = documents.operations.map { operation in
            Operation(
                id: operation.identifier,
                body: operation.documentText,
                name: operation.operation.ast.name?.value,
                type: operation.operation.ast.operation.rawValue,
            )
        }
    }
}
