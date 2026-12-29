import Foundation

struct DocumentContext {
    let fragments: [String: ResolvedSelectionSet]
    let projectionFiles: [String: URL]

    init(_ documents: ResolvedDocuments) {
        var fragments: [String: ResolvedSelectionSet] = [:]
        var projectionFiles: [String: URL] = [:]
        for document in documents.documents {
            for case .fragment(let fragment) in document.resolvedDefinitions {
                let name = fragment.fragment.ast.name.value
                let selection = fragment.resolvedSelectionSet
                fragments[name] = selection
                if selection.requiresFileprivateConstruction {
                    projectionFiles[name] = document.document.url
                }
            }
        }
        self.fragments = fragments
        self.projectionFiles = projectionFiles
    }
}

extension ResolvedSelectionSet {
    fileprivate var requiresFileprivateConstruction: Bool {
        if !responseCases.isEmpty {
            return responseCases.contains { $0.selection.requiresFileprivateConstruction }
        }
        return values.contains { selection in
            if case .field(let field, _) = selection {
                return field.type.unwrappedMap()?.requiresFileprivateConstruction == true
            }
            return needsSelectionFlag(selection)
        }
    }
}
