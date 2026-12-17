struct ResolvedDocuments {
    struct DecodingRequirements: Sendable {
        var directiveVariables = false
        var ancestorTypenames = false
    }

    let documents: [ResolvedDocument]
    let requiresIndirectNullable: Bool
    let decodingRequirements: DecodingRequirements
    let usedTypes: Set<String>

    var operations: [ResolvedOperation] {
        documents.flatMap(\.resolvedDefinitions).compactMap { definition in
            guard case .operation(let operation) = definition else { return nil }
            return operation
        }
    }
}
