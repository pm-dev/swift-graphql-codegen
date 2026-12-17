struct OperationTextResolver {
    let fragmentLookup: [String: Document.Fragment]
    let operationAST: GraphQLAST.OperationDefinition

    func fragmentSpreadsDeep(responseAliases: inout Set<String>) throws -> [Document.Fragment] {
        var result: [Document.Fragment] = []
        var visited: Set<String> = []
        var stack: [GraphQLAST.SelectionSet] = [operationAST.selectionSet]
        while let current = stack.popLast() {
            for selection in current.selections {
                switch selection {
                case .inlineFragment(let inlineFragment):
                    stack.append(inlineFragment.selectionSet)
                case .fragmentSpread(let fragmentSpread):
                    guard visited.insert(fragmentSpread.name.value).inserted else { continue }
                    guard let fragment = fragmentLookup[fragmentSpread.name.value] else {
                        throw Codegen.Error(description: """
                        Fragment spread '...\(fragmentSpread.name.value)' used in operation \
                        \(operationAST.name?.value ?? "")
                        but no definition was found for the fragment.
                        """)
                    }
                    result.append(fragment)
                    stack.append(fragment.ast.selectionSet)
                case .field(let field):
                    if let alias = field.alias { responseAliases.insert(alias.value) }
                    if let selectionSet = field.selectionSet {
                        stack.append(selectionSet)
                    }
                }
            }
        }
        return result
    }
}
