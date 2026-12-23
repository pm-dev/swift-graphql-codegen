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
            "File: \(url)\n\n\(operationErrors.map(\.description).joined(separator: "\n\n"))"
        }
    }

    struct OperationError {
        let operationName: String?
        let errors: [String]

        var description: String {
            "Operation: \(operationName ?? "<unnamed>")\n\n\(errors.joined(separator: "\n\n"))"
        }
    }

    private struct ValidationResult: Decodable {
        let operationsAreValid: Bool
        let deprecations: [[GraphQLIssue]]
    }

    let schemaJSON: String
    let documents: Documents
    let graphQLJS: GraphQLJS

    func validate(deprecationPolicy: Configuration.Input.DeprecationPolicy) throws -> [DeprecationUsageValidator.Diagnostic] {
        guard !documents.documents.isEmpty else { return [] }
        let data = try graphQLJS.validateDocuments(
            documents.documents.map(\.sourceText),
            schemaJSON: schemaJSON,
            excludeDeprecated: deprecationPolicy == .exclude
        )
        let result = try JSONDecoder().decode(ValidationResult.self, from: data)
        let diagnostics = try DeprecationUsageValidator(documents: documents, policy: deprecationPolicy)
            .validate(result.deprecations)
        if !result.operationsAreValid {
            try validateOperations()
        }
        return diagnostics
    }

    private func validateOperations() throws {
        let operationsByDocument = documents.documents.map { document in
            document.definitions.compactMap { definition -> Document.Operation? in
                guard case .operation(let operation) = definition else { return nil }
                return operation
            }
        }
        let operations = operationsByDocument.flatMap { $0 }
        guard !operations.isEmpty else { return }

        let errorsJSON = try graphQLJS.validateOperations(
            operations.map(\.expandedText),
            schemaJSON: schemaJSON
        )
        let validationErrors = try JSONDecoder().decode([[GraphQLIssue]].self, from: errorsJSON)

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
