import Foundation

struct DocumentsValidator {
    struct ValidationError: CustomStringConvertible, Error {
        let documentErrors: [DocumentError]

        var description: String {
            "Validation Failed:\n\n\(documentErrors.map(\.description).joined(separator: "\n\n"))"
        }
    }

    struct DocumentError {
        let url: URL
        let operationErrors: [OperationError]

        var description: String {
            "Operation file: \(url)\n\n\(operationErrors.map(\.description).joined(separator: "\n\n"))"
        }
    }

    struct OperationError {
        let operationName: String?
        let errors: [String]

        var description: String {
            "Operation: \(operationName ?? "<unnamed>")\n\n\(errors.joined(separator: "\n\n"))"
        }
    }

    let schemaJSON: String
    let documents: Documents
    let graphQLJS: GraphQLJS

    func validate() throws {
        let operationsByDocument = documents.documents.map { document in
            document.definitions.compactMap { definition -> Document.Operation? in
                guard case .operation(let operation) = definition else { return nil }
                return operation
            }
        }
        let operations = operationsByDocument.flatMap { $0 }
        guard !operations.isEmpty else { return }

        if operations.count > 1, operations.allSatisfy({ $0.ast.name != nil }) {
            let batch = operations.map(\.location) + documents.referencedFragments.values.map(\.location)
            // Separate requests can share an operation name. Only trust a successful batch.
            let issues = try graphQLJS.validateDocuments([batch], schemaJSON: schemaJSON)
            if issues[0].isEmpty { return }
        }

        let validationErrors = try graphQLJS.validateDocuments(
            operations.map { [$0.location] + $0.fragments.map(\.location) },
            schemaJSON: schemaJSON
        )

        var documentErrors: [DocumentError] = []
        var validationIndex = 0
        for (document, operations) in zip(documents.documents, operationsByDocument) {
            var operationErrors: [OperationError] = []
            for operation in operations {
                let errors = validationErrors[validationIndex]
                validationIndex += 1
                if !errors.isEmpty {
                    operationErrors.append(
                        OperationError(
                            operationName: operation.ast.name?.value,
                            errors: errors.map(\.description)
                        )
                    )
                }
            }
            if !operationErrors.isEmpty {
                documentErrors.append(
                    DocumentError(url: document.url, operationErrors: operationErrors)
                )
            }
        }
        if !documentErrors.isEmpty {
            throw ValidationError(documentErrors: documentErrors)
        }
    }
}
