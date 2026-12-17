import Foundation

struct DocumentsWriter {
    enum DefinitionPlan {
        case fragment(
            ResolvedFragment,
            includesSelectionSet: Bool,
            declaration: GeneratedTypeDeclaration
        )
        case operation(ResolvedOperation, GeneratedTypeDeclaration)

        var declaration: GeneratedTypeDeclaration {
            switch self {
            case .fragment(_, _, let declaration), .operation(_, let declaration): declaration
            }
        }
    }

    struct DocumentPlan {
        let document: Document
        let definitions: [DefinitionPlan]
    }

    let documentPlans: [DocumentPlan]

    var topLevelDeclarations: [GeneratedTypeDeclaration] {
        documentPlans.flatMap(\.definitions).map(\.declaration)
    }

    init(resolvedDocuments: ResolvedDocuments) throws {
        var documentPlans: [DocumentPlan] = []
        for resolvedDocument in resolvedDocuments.documents {
            var definitions: [DefinitionPlan] = []
            for definition in resolvedDocument.resolvedDefinitions {
                switch definition {
                case .operation(let operation):
                    let declaration = try GeneratedTypeDeclaration(
                        name: SwiftTypeIdentifier(
                            operation: operation.operation,
                            in: resolvedDocument.document
                        ),
                        origin: .operation(
                            name: operation.operation.ast.name?.value,
                            file: resolvedDocument.document.url
                        )
                    )
                    definitions.append(.operation(operation, declaration))
                case .fragment(let name):
                    guard let fragment = resolvedDocuments.fragmentLookup[name] else { continue }
                    let includesSelectionSet = resolvedDocuments.fulfilledFragments.contains(name)
                    let declaration = GeneratedTypeDeclaration(
                        name: SwiftTypeIdentifier(capitalizing: name),
                        origin: .fragment(name: name, file: fragment.fragment.file)
                    )
                    definitions.append(
                        .fragment(
                            fragment,
                            includesSelectionSet: includesSelectionSet,
                            declaration: declaration
                        )
                    )
                }
            }
            documentPlans.append(
                DocumentPlan(document: resolvedDocument.document, definitions: definitions)
            )
        }
        self.documentPlans = documentPlans
    }

    func write(configuration: Configuration, using fileOutput: FileOutput) throws {
        try validateOutputURLs(configuration: configuration)
        if case .directory(let url) = configuration.output.documents.directory {
            fileOutput.createDirectory(at: url)
        }
        var obsolete = try previouslyGeneratedFileURLs(configuration: configuration)
        for plannedDocument in documentPlans {
            let document = plannedDocument.document
            var file = SwiftFileWriter()
            file.setHeader(configuration.output.documents.header)
            file.setImports(configuration.output.documents.importedModules)
            for definition in plannedDocument.definitions {
                switch definition {
                case .operation(let resolvedOperation, let declaration):
                    let operation = OperationBuilder(
                        configuration: configuration,
                        document: document,
                        resolvedOperation: resolvedOperation,
                        typeName: declaration.name
                    )
                    try file.addType(operation.buildable())
                case .fragment(let resolvedFragment, let includesSelectionSet, let declaration):
                    let fragment = FragmentBuilder(
                        configuration: configuration,
                        document: document,
                        resolvedFragment: resolvedFragment,
                        typeName: declaration.name,
                        includesSelectionSet: includesSelectionSet
                    )
                    try file.addType(fragment.buildable())
                }
            }
            let url = document.outputURL(configuration)
            // A case-only rename can read identical bytes from a path scheduled for removal.
            let samePath = obsolete.remove(url) != nil
            try file.write(to: url, configuration: configuration, using: fileOutput, skipIfUnchanged: samePath)
        }
        fileOutput.removeFiles(at: obsolete)
    }

    private func previouslyGeneratedFileURLs(configuration: Configuration) throws -> Set<URL> {
        let directories: [URL]
        switch configuration.output.documents.directory {
        case .definition:
            directories = configuration.input.documentDirectories
        case .directory(let directory):
            directories = [directory]
        }
        return try Set(
            directories
                .sorted { $0.path < $1.path }
                .flatMap(generatedFileURLs(in:))
        )
    }

    private func generatedFileURLs(in directory: URL) throws -> [URL] {
        guard FileManager.default.fileExists(atPath: directory.path(percentEncoded: false)) else {
            return []
        }
        return try FileManager.default.regularFiles(in: directory, withSuffix: ".graphql.swift")
    }

    private func validateOutputURLs(configuration: Configuration) throws {
        var sourceByOutputURL: [URL: URL] = [:]
        for plannedDocument in documentPlans {
            let document = plannedDocument.document
            let outputURL = document.outputURL(configuration).standardizedFileURL
            if let existingSource = sourceByOutputURL[outputURL] {
                throw Codegen.Error(description: """
                Multiple GraphQL documents resolve to the same generated output file:
                Output: \(outputURL)
                Sources:
                \(existingSource)
                \(document.url)
                """)
            }
            sourceByOutputURL[outputURL] = document.url
        }
    }
}
