struct DocumentContext {
    let fragments: [String: ResolvedSelectionSet]

    init(_ documents: ResolvedDocuments) {
        var fragments: [String: ResolvedSelectionSet] = [:]
        for document in documents.documents {
            for case .fragment(let fragment) in document.resolvedDefinitions {
                fragments[fragment.fragment.ast.name.value] = fragment.resolvedSelectionSet
            }
        }
        self.fragments = fragments
    }
}
