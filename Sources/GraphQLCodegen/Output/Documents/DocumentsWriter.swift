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

        func addTypes(
            to file: inout SwiftFileWriter,
            context: DocumentContext,
            document: Document,
            httpPlan: HTTPGenerationPlan?,
        ) throws {
            let type: SwiftTypeBuilder
            switch self {
            case .operation(let operation, let declaration):
                let supportsHTTP = httpPlan?.kinds.contains(operation.kind) == true
                type = try OperationBuilder(
                    context: context,
                    httpPlan: supportsHTTP ? httpPlan : nil,
                    document: document,
                    resolvedOperation: operation,
                    typeName: declaration.name,
                ).buildable()
            case .fragment(let fragment, let declaration):
                let projection = try context.fragment(named: fragment.fragment.ast.name.value)
                let models = ResponseModelBuilder(context: context, file: document.url)
                type = try projection.build(
                    using: models,
                    name: declaration.name,
                    description: fragment.fragment.ast.description?.value,
                )
            }
            file.addType(type)
            if case .fragment = self, let alias = context.configuration.output.typeNames.fragmentAliases[declaration.name] {
                file.addType(FragmentAlias(name: alias, fragment: declaration.name))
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

    private typealias GeneratedDocument = (index: Int, source: Result<SwiftFileWriter.Source, Error>)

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

    private let httpPlan: HTTPGenerationPlan?

    init(
        httpPlan: HTTPGenerationPlan?,
        outputLocation: Configuration.Output.DocumentOutputLocation,
        resolvedDocuments: ResolvedDocuments,
    ) throws {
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

    func write(configuration: Configuration, using fileOutput: FileOutput) async throws {
        if case .directory(let url) = configuration.output.documents.directory {
            fileOutput.createDirectory(at: url)
        }

        // Only documents defining a restricted fragment can receive extensions from later batches.
        let context = DocumentContext(documentPlans, configuration: configuration)
        let destinations = Set(context.projectionFiles.values)
        var deferred: [(DocumentPlan, String)] = []
        var extensions: [URL: String] = [:]
        let batchSize = ProcessInfo.processInfo.activeProcessorCount
        for start in stride(from: 0, to: documentPlans.count, by: batchSize) {
            let batch = documentPlans[start...].prefix(batchSize)
            // Surface generation and staging errors in document order.
            for (index, source) in await generateBatch(batch, context: context) {
                let document = documentPlans[index]
                let (body, externalExtensions) = try source.get()
                for (destination, block) in externalExtensions {
                    extensions[destination, default: ""] += "\n" + block
                }
                if destinations.contains(document.document.url) {
                    deferred.append((document, body))
                } else {
                    try body.write(to: document.outputURL, using: fileOutput)
                }
            }
        }
        for (document, body) in deferred {
            let source = body + (extensions[document.document.url] ?? "")
            try source.write(to: document.outputURL, using: fileOutput)
        }
    }

    private func generateBatch(
        _ batch: ArraySlice<DocumentPlan>,
        context: DocumentContext,
    ) async -> [GeneratedDocument] {
        let generated = await withTaskGroup(of: GeneratedDocument.self) { group in
            for index in batch.indices {
                group.addTask {
                    (index, Result { try generate(batch[index], context: context) })
                }
            }
            return await group.reduce(into: [GeneratedDocument]()) { $0.append($1) }
        }
        return generated.sorted { $0.index < $1.index }
    }

    private func generate(_ plannedDocument: DocumentPlan, context: DocumentContext) throws -> SwiftFileWriter.Source {
        let configuration = context.configuration
        var file = SwiftFileWriter(
            header: configuration.output.documents.header,
            importedModules: configuration.output.documents.importedModules,
        )
        for definition in plannedDocument.definitions {
            try definition.addTypes(
                to: &file,
                context: context,
                document: plannedDocument.document,
                httpPlan: httpPlan,
            )
        }
        return file.source(configuration: configuration)
    }

    private func generatedFileURLs(in directory: URL) throws -> [URL] {
        guard FileManager.default.fileExists(atPath: directory.path(percentEncoded: false)) else {
            return []
        }
        return try FileManager.default.regularFiles(in: directory, withSuffix: ".graphql.swift")
    }
}
