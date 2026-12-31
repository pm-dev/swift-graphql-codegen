import Foundation

struct DocumentContext {
    let configuration: Configuration
    private(set) var projectionFiles: [String: URL] = [:]

    private var fragments: [String: FragmentProjection] = [:]

    init(_ documents: [DocumentsWriter.DocumentPlan], configuration: Configuration) {
        var configuration = configuration
        if !configuration.output.documentsCanUseSchema {
            configuration.output.typeNames.schemaTypes = []
        }
        self.configuration = configuration
        let types = configuration.output.typeNames
        for document in documents {
            for case .fragment(let fragment, let declaration) in document.definitions {
                let name = fragment.fragment.ast.name.value
                let selection = fragment.resolvedSelectionSet
                fragments[name] = FragmentProjection(
                    name: name,
                    selection: selection,
                    declaration: declaration.name,
                    types: types,
                )
                if selection.requiresFileprivateConstruction {
                    projectionFiles[name] = document.document.url
                }
            }
        }
    }

    func fragment(named name: String) throws -> FragmentProjection {
        guard let fragment = fragments[name] else {
            throw Codegen.Error(description: "Missing fragment \(name)")
        }
        return fragment
    }
}

extension ResolvedSelectionSet {
    fileprivate var requiresFileprivateConstruction: Bool {
        if !responseCases.isEmpty {
            return responseCases.contains { $0.selection.requiresFileprivateConstruction }
        }
        return values.contains { selection in
            if case .field(let field, _) = selection {
                return field.isMasked || field.type.unwrappedMap()?.requiresFileprivateConstruction == true
            }
            return needsSelectionFlag(selection)
        }
    }
}
