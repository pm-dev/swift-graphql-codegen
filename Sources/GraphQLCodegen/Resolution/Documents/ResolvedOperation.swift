struct ResolvedOperation {
    let operation: Document.Operation
    let documentText: String
    let resolvedSelectionSet: ResolvedSelectionSet
    let fragmentDirectiveVariableNames: Set<String>

    var requiresResponseDecodingContext: Bool {
        !fragmentDirectiveVariableNames.isEmpty
    }
}
