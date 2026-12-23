import Foundation

struct DeprecationUsageValidator {
    struct Diagnostic: CustomStringConvertible {
        let documentURL: URL
        let issues: [GraphQLIssue]

        var description: String {
            """
            File: \(documentURL)

            \(issues.map(\.description).joined(separator: "\n\n"))
            """
        }
    }

    struct ExcludedUsageError: CustomStringConvertible, Error {
        let diagnostics: [Diagnostic]

        var description: String {
            """
            Deprecated schema member usage is excluded:

            \(diagnostics.map(\.description).joined(separator: "\n\n"))
            """
        }
    }

    let documents: Documents
    let policy: Configuration.Input.DeprecationPolicy

    func validate(_ issuesByDocument: [[GraphQLIssue]]) throws -> [Diagnostic] {
        let diagnostics = zip(documents.documents, issuesByDocument).compactMap { document, issues -> Diagnostic? in
            guard !issues.isEmpty else { return nil }
            return Diagnostic(documentURL: document.url, issues: issues)
        }

        if case .exclude = policy, !diagnostics.isEmpty {
            throw ExcludedUsageError(diagnostics: diagnostics)
        }
        return diagnostics
    }
}
