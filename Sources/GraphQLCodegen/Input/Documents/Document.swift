import Foundation

struct Document: Sendable {
    enum Definition: Sendable {
        case operation(Operation)
        case fragment(String)
    }

    struct Operation: Sendable {
        let ast: GraphQLAST.OperationDefinition
        let canonicalText: String
        let documentText: String

        func text(minified: Bool) -> String {
            minified ? canonicalText : documentText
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
