extension SelectionCondition {
    static func decodeDirectiveVariables(_ names: Set<String>) -> [String] {
        names.sorted().map { name in
            let key = SwiftSource(value: name).singleLineStringLiteral
            return "let __directive_\(name) = try decoder.graphQLDirectiveVariable(\(key))"
        }
    }

    func decodingSource(using properties: SelectionProperties? = nil) -> String {
        if let flag = properties?.flags[self] { return flag.name }
        switch self {
        case .always: return "true"
        case .never: return "false"
        case .marker(let key, _, 0): return "container.contains(.\(key))"
        case .marker(let key, _, let depth):
            return "decoder.graphQLAncestorContains(\"\(key)\", levelsUp: \(depth))"
        case .typename:
            preconditionFailure("Concrete type conditions must be resolved by response case planning")
        case .include(let variable): return "__directive_\(variable)"
        case .skip(let variable): return "!__directive_\(variable)"
        case .and(let conditions):
            let predicate = conditions
                .map { $0.decodingSource(using: properties) }
                .joined(separator: " && ")
            return "(\(predicate))"
        case .or(let conditions):
            let predicate = conditions
                .map { $0.decodingSource(using: properties) }
                .joined(separator: " || ")
            return "(\(predicate))"
        }
    }

    func selecting(_ expression: String, using properties: SelectionProperties? = nil) -> String {
        self == .always ? expression : "\(decodingSource(using: properties)) ? \(expression) : nil"
    }
}
