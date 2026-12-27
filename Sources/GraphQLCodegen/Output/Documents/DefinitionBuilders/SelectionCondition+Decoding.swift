extension SelectionCondition {
    static func decodeDirectiveVariables(_ names: Set<String>) -> [String] {
        names.sorted().map { name in
            "let __directive_\(name) = try decoder.graphQLDirectiveVariable(\(SwiftSource(value: name).singleLineStringLiteral))"
        }
    }

    var decodingSource: String {
        switch self {
        case .always: return "true"
        case .never: return "false"
        case .marker(let key, _, 0): return "container.contains(.\(key))"
        case .marker(let key, _, let depth):
            return "GraphQLResponseDecodingContext.ancestorContains(\"\(key)\", levelsUp: \(depth))"
        case .typename(let typename):
            return "__typename == \(SwiftSource(value: typename).singleLineStringLiteral)"
        case .ancestorTypename(let typename, let levelsUp):
            return "GraphQLResponseDecodingContext.ancestorTypename(levelsUp: \(levelsUp)) == " +
                SwiftSource(value: typename).singleLineStringLiteral
        case .include(let variable): return "__directive_\(variable)"
        case .skip(let variable): return "!__directive_\(variable)"
        case .and(let conditions):
            return "(" + conditions.map(\.decodingSource).joined(separator: " && ") + ")"
        case .or(let conditions):
            return "(" + conditions.map(\.decodingSource).joined(separator: " || ") + ")"
        }
    }

    func selecting(_ expression: String) -> String {
        self == .always ? expression : "\(decodingSource) ? \(expression) : nil"
    }
}
