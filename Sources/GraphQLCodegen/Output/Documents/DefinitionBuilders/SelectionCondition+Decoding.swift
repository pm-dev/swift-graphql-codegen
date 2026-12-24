extension SelectionCondition {
    static func decodingContextGuard(error decodingError: String, indentation: String) -> [String] {
        [
            "guard let decodingContext = " +
                "decoder.userInfo[.graphQLResponseDecodingContext] as? GraphQLResponseDecodingContext else {",
            "\(indentation)throw \(decodingError).dataCorrupted(\(decodingError).Context(",
            "\(indentation)\(indentation)codingPath: decoder.codingPath,",
            "\(indentation)\(indentation)debugDescription: \"Conditional selections require operation directive variables.\"",
            "\(indentation)))",
            "}",
        ]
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
        case .include(let variable):
            return "decodingContext.directiveVariables[\(SwiftSource(value: variable).singleLineStringLiteral)] == true"
        case .skip(let variable):
            return "decodingContext.directiveVariables[\(SwiftSource(value: variable).singleLineStringLiteral)] != true"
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
