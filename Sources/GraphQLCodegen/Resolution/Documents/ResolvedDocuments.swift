struct ResolvedDocuments {
    let documents: [ResolvedDocument]
    let fulfilledFragments: Set<String>
    let hasMutation: Bool
    let hasSubscription: Bool
    let requiresIndirectNullable: Bool
    let requiresResponseDecodingContext: Bool
    let usedTypes: Set<String>
}
