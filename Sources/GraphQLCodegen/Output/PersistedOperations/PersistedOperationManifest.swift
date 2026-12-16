import CryptoKit
import Foundation

public struct PersistedOperationManifest: Codable, Sendable {
    public struct Operation: Codable, Sendable {
        public let id: String
        public let body: String
        public let name: String?
        public let type: String
    }

    private static func hash(_ sourceText: String) -> String {
        let digits = Array("0123456789abcdef")
        let characters = SHA256.hash(data: Data(sourceText.utf8)).flatMap { byte in
            [digits[Int(byte >> 4)], digits[Int(byte & 0x0f)]]
        }
        return String(characters)
    }

    public let format: String
    public let version: Int
    public var operations: [Operation]

    init(documents: Documents, minifyDocument: Bool) {
        self.format = "apollo-persisted-query-manifest"
        self.version = 1
        self.operations = documents.documents
            .flatMap(\.definitions)
            .compactMap { definition -> Operation? in
                guard case .operation(let operation) = definition else { return nil }
                let documentText = minifyDocument
                    ? operation.canonicalText
                    : operation.documentText
                return Operation(
                    id: Self.hash(documentText),
                    body: documentText,
                    name: operation.ast.name?.value,
                    type: operation.ast.operation.rawValue
                )
            }
    }
}
