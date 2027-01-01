import Foundation

struct DocumentsValidator {
    struct ValidationError: CustomStringConvertible, Error {
        let documentErrors: [DocumentError]

        var description: String {
            let details = documentErrors
                .map(\.description)
                .joined(separator: "\n\n")
            return "Validation Failed:\n\n\(details)"
        }
    }

    struct DocumentError {
        let url: URL
        let operationErrors: [OperationError]

        var description: String {
            let details = operationErrors
                .map(\.description)
                .joined(separator: "\n\n")
            return "Operation file: \(url)\n\n\(details)"
        }
    }

    struct OperationError {
        let operationName: String?
        let errors: [String]

        var description: String {
            let name = operationName ?? "<unnamed>"
            let details = errors.joined(separator: "\n\n")
            return "Operation: \(name)\n\n\(details)"
        }
    }

    let schemaJSON: String
    let documents: Documents
    let graphQLJS: GraphQLJS

    func validate(insertions: [URL: [FragmentMarkers.Insertion]] = [:]) throws {
        let operationsByDocument = documents.documents.map { document in
            document.definitions.compactMap { definition -> Document.Operation? in
                guard case .operation(let operation) = definition else { return nil }
                return operation
            }
        }
        let operations = operationsByDocument.flatMap { $0 }
        guard !operations.isEmpty else { return }

        func validateGroups(_ groups: [[Document.DefinitionLocation]]) throws -> [[GraphQLIssue]] {
            try graphQLJS.validateDocuments(
                groups,
                documents: documents.documents,
                insertions: insertions,
                schemaJSON: schemaJSON,
            )
        }

        let batch = operations.map(\.location) + documents.referencedFragments.values.map(\.location)
        if try validateGroups([batch])[0].isEmpty { return }

        // Separate requests can be valid individually even when the batch fails.
        let validationErrors = try validateGroups(
            operations.map { [$0.location] + $0.fragments.map(\.location) },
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
                            errors: errors.map(\.description),
                        ),
                    )
                }
            }
            if !operationErrors.isEmpty {
                documentErrors.append(
                    DocumentError(url: document.url, operationErrors: operationErrors),
                )
            }
        }
        if !documentErrors.isEmpty {
            throw ValidationError(documentErrors: documentErrors)
        }
    }
}
