import CryptoKit
import Foundation

struct ResolvedOperation {
    final class Response: Identifiable, Sendable {
        let selectionSet: ResolvedSelectionSet

        init(_ selectionSet: ResolvedSelectionSet) {
            self.selectionSet = selectionSet
        }
    }

    let operation: Document.Operation
    let documentText: String
    let response: Response
    let fragmentDirectiveVariableNames: Set<String>

    var kind: GraphQLAST.OperationType { operation.ast.operation }

    var identifier: String {
        CryptoKit.SHA256.hash(data: Array(documentText.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }

    var hasVariables: Bool {
        operation.ast.variableDefinitions?.isEmpty == false
    }

    var requiresResponseDecodingContext: Bool {
        !fragmentDirectiveVariableNames.isEmpty
    }
}
