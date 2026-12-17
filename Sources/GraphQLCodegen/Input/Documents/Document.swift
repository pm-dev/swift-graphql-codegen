import Foundation

struct Document: Sendable {
    enum Definition: Sendable {
        case operation(Operation)
        case fragment(String)
    }

    struct Operation: Sendable {
        let ast: GraphQLAST.OperationDefinition
        let sourceText: Substring
        let fragments: [Fragment]

        var expandedText: String {
            ([String(sourceText)] + fragments.map { String($0.sourceText) }).joined(separator: "\n")
        }
    }

    struct Fragment {
        let file: URL
        let ast: GraphQLAST.FragmentDefinition
        let sourceText: Substring
    }

    let url: URL
    let definitions: [Definition]
    let relativePath: String
    let sourceText: String
}
