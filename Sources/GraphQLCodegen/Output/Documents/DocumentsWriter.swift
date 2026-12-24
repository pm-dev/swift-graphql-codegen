import Foundation

struct DocumentsWriter {
    enum DefinitionPlan {
        case fragment(ResolvedFragment, GeneratedTypeDeclaration)
        case operation(ResolvedOperation, GeneratedTypeDeclaration)

        var declaration: GeneratedTypeDeclaration {
            switch self {
            case .fragment(_, let declaration), .operation(_, let declaration): declaration
            }
        }

        init(_ definition: ResolvedDefinition, in document: Document) throws {
            switch definition {
            case .operation(let operation):
                let declaration = try GeneratedTypeDeclaration(
                    name: SwiftTypeIdentifier(operation: operation.operation, in: document),
                    origin: .operation(name: operation.operation.ast.name?.value, file: document.url),
                )
                self = .operation(operation, declaration)
            case .fragment(let fragment):
                let name = fragment.fragment.ast.name.value
                let declaration = GeneratedTypeDeclaration(
                    name: SwiftTypeIdentifier(capitalizing: name),
                    origin: .fragment(name: name, file: fragment.fragment.file),
                )
                self = .fragment(fragment, declaration)
            }
        }

        func buildable(
            context: DocumentContext,
            configuration: Configuration,
            document: Document,
            httpPlan: HTTPGenerationPlan?,
        ) throws -> SwiftTypeBuildable {
            switch self {
            case .operation(let operation, let declaration):
                try OperationBuilder(
                    context: context,
                    httpPlan: httpPlan.flatMap { $0.kinds.contains(operation.kind) ? $0 : nil },
                    configuration: configuration,
                    document: document,
                    resolvedOperation: operation,
                    typeName: declaration.name,
                ).buildable()
            case .fragment(let fragment, let declaration):
                try FragmentBuilder(
                    context: context,
                    configuration: configuration,
                    document: document,
                    resolvedFragment: fragment,
                    typeName: declaration.name,
                ).buildable()
            }
        }
    }

    struct DocumentPlan {
        let document: Document
        let outputURL: URL
        let definitions: [DefinitionPlan]

        init(
            _ resolvedDocument: ResolvedDocument,
            outputLocation: Configuration.Output.DocumentOutputLocation,
        ) throws {
            let document = resolvedDocument.document
            self.document = document
            self.outputURL = outputLocation.outputURL(for: document)
            self.definitions = try resolvedDocument.resolvedDefinitions.map {
                try DefinitionPlan($0, in: document)
            }
        }
    }

    private struct FragmentAlias: SwiftTypeBuildable {
        let name: String
        let fragment: SwiftTypeIdentifier

        func build(configuration: Configuration) -> [String] {
            let access = configuration.output.documents.accessLevel == .public ? "public " : ""
            return ["\(access)typealias \(name) = \(fragment.source)"]
        }
    }

    let documentPlans: [DocumentPlan]
    let topLevelDeclarations: [GeneratedTypeDeclaration]

    private let context: DocumentContext
    private let httpPlan: HTTPGenerationPlan?

    init(
        httpPlan: HTTPGenerationPlan?,
        outputLocation: Configuration.Output.DocumentOutputLocation,
        resolvedDocuments: ResolvedDocuments,
    ) throws {
        self.context = DocumentContext(resolvedDocuments)
        self.httpPlan = httpPlan
        self.documentPlans = try resolvedDocuments.documents.map {
            try DocumentPlan($0, outputLocation: outputLocation)
        }
        self.topLevelDeclarations = documentPlans.flatMap { $0.definitions.map(\.declaration) }
    }

    func obsoleteFileURLs(configuration: Configuration) throws -> Set<URL> {
        let directories = switch configuration.output.documents.directory {
        case .definition: configuration.input.documentDirectories
        case .directory(let directory): [directory]
        }
        // Enumeration can return an absolute URL for a relative output or /private/tmp for /tmp.
        // Preserve filename case so case-only renames still replace the old file.
        let planned = Set(documentPlans.lazy.map(\.outputURL.standardizedFileURL))
        return try Set(
            directories
                .sorted { $0.path < $1.path }
                .flatMap(generatedFileURLs(in:))
                .filter { !planned.contains($0.standardizedFileURL) },
        )
    }

    func write(configuration: Configuration, using fileOutput: FileOutput) throws {
        if case .directory(let url) = configuration.output.documents.directory {
            fileOutput.createDirectory(at: url)
        }

        for plannedDocument in documentPlans {
            var file = SwiftFileWriter()
            file.setHeader(configuration.output.documents.header)
            file.setImports(configuration.output.documents.importedModules)
            for definition in plannedDocument.definitions {
                try file.addType(definition.buildable(
                    context: context,
                    configuration: configuration,
                    document: plannedDocument.document,
                    httpPlan: httpPlan,
                ))
                if case .fragment(_, let declaration) = definition,
                   let alias = configuration.output.typeNames.fragmentAliases[declaration.name] {
                    file.addType(FragmentAlias(name: alias, fragment: declaration.name))
                }
            }
            try file.write(to: plannedDocument.outputURL, configuration: configuration, using: fileOutput)
        }
    }

    private func generatedFileURLs(in directory: URL) throws -> [URL] {
        guard FileManager.default.fileExists(atPath: directory.path(percentEncoded: false)) else {
            return []
        }
        return try FileManager.default.regularFiles(in: directory, withSuffix: ".graphql.swift")
    }
}
