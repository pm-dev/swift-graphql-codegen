import Foundation

struct DocumentsLoader {
    private enum ParsedDefinition {
        case fragment(String)
        case operation(ast: GraphQLAST.OperationDefinition, sourceText: Substring)
    }

    private struct ParsedDocument {
        let definitions: [ParsedDefinition]
        let relativePath: String
        let source: GraphQLSource
    }

    let configuration: Configuration
    let graphQLJS: GraphQLJS

    func load() throws -> Documents {
        let excludedSchemaURL: URL?
        if case .SDLSchemaFile(let schemaFileURL) = configuration.input.schemaSource {
            excludedSchemaURL = schemaFileURL
        } else {
            excludedSchemaURL = nil
        }
        let requiringUniqueFilenames =
            switch configuration.output.documents.directory {
            case .definition: false
            case .directory: true
            }
        let documentFiles = try DocumentScanner(
            directories: configuration.input.documentDirectories
        ).scan(excluding: excludedSchemaURL, requiringUniqueFilenames: requiringUniqueFilenames)
        var fragmentLookup: [String: Document.Fragment] = [:]
        let parsedDocuments = try parse(
            documentFiles,
            fragmentLookup: &fragmentLookup
        )
        return try prepare(parsedDocuments, fragmentLookup: fragmentLookup)
    }

    private func parse(
        _ documentFiles: [DocumentScanner.DocumentFile],
        fragmentLookup: inout [String: Document.Fragment]
    ) throws -> [ParsedDocument] {
        var documents: [ParsedDocument] = []
        documents.reserveCapacity(documentFiles.count)
        for documentFile in documentFiles {
            let source = try GraphQLSource(contentsOf: documentFile.url)
            let ast = try source.parse {
                try graphQLJS.parse($0, file: source.url)
            }
            var definitions: [ParsedDefinition] = []
            definitions.reserveCapacity(ast.definitions.count)
            for definition in ast.definitions {
                switch definition {
                case .operation(let operation):
                    definitions.append(.operation(
                        ast: operation,
                        sourceText: source.text[utf16Range: operation.loc.utf16Range]
                    ))
                case .fragment(let fragment):
                    if let existing = fragmentLookup[fragment.name.value] {
                        throw Codegen.Error(description: """
                        Fragment '\(fragment.name.value)' must be unique across all documents.
                        \(existing.file)
                        \(source.url)
                        """)
                    }
                    definitions.append(.fragment(fragment.name.value))
                    fragmentLookup[fragment.name.value] = Document.Fragment(
                        file: source.url,
                        ast: fragment,
                        sourceText: source.text[utf16Range: fragment.loc.utf16Range]
                    )
                }
            }
            documents.append(
                ParsedDocument(
                    definitions: definitions,
                    relativePath: documentFile.relativePath,
                    source: source
                )
            )
        }
        return documents
    }

    private func prepare(
        _ documents: [ParsedDocument],
        fragmentLookup: [String: Document.Fragment]
    ) throws -> Documents {
        var responseAliases: Set<String> = []
        var referencedFragments: [String: Document.Fragment] = [:]
        var updatedDocuments: [Document] = []
        updatedDocuments.reserveCapacity(documents.count)
        for document in documents {
            var updatedDefinitions: [Document.Definition] = []
            updatedDefinitions.reserveCapacity(document.definitions.count)
            for definition in document.definitions {
                switch definition {
                case .operation(let operationAST, let operationSourceText):
                    let fragments = try OperationTextResolver(
                        fragmentLookup: fragmentLookup,
                        operationAST: operationAST
                    ).fragmentSpreadsDeep(responseAliases: &responseAliases)
                    for fragment in fragments {
                        referencedFragments[fragment.ast.name.value] = fragment
                    }
                    updatedDefinitions.append(
                        .operation(Document.Operation(
                            file: document.source.url,
                            ast: operationAST,
                            sourceText: operationSourceText,
                            fragments: fragments
                        ))
                    )
                case .fragment(let name):
                    updatedDefinitions.append(.fragment(name))
                }
            }
            updatedDocuments.append(
                Document(
                    url: document.source.url,
                    definitions: updatedDefinitions,
                    relativePath: document.relativePath,
                    sourceText: document.source.text
                )
            )
        }
        return Documents(
            documents: updatedDocuments,
            responseAliases: responseAliases,
            referencedFragments: referencedFragments
        )
    }
}
