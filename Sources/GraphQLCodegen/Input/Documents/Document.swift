import Foundation

struct Document: Sendable {
    enum Definition: Sendable {
        case operation(Operation)
        case fragment(String)
    }

    typealias DefinitionLocation = (file: URL, start: Int)

    struct Operation: Sendable {
        let file: URL
        let ast: GraphQLAST.OperationDefinition
        let sourceText: Substring
        let fragments: [Fragment]

        var location: DefinitionLocation { (file, ast.loc.start) }
    }

    struct Fragment {
        let file: URL
        let ast: GraphQLAST.FragmentDefinition
        let sourceText: Substring

        var location: DefinitionLocation { (file, ast.loc.start) }
    }

    let url: URL
    let definitions: [Definition]
    let relativePath: String
    let sourceText: String
}
