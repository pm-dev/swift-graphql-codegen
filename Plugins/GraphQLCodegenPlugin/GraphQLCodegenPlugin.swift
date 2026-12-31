import Foundation
import PackagePlugin

@main
struct GraphQLCodegenPlugin: BuildToolPlugin {
    fileprivate enum PluginError: Error, CustomStringConvertible {
        case missingConfiguration(URL)
        case unsupportedOutputDirectory(String)
        case unsupportedSchemaSource(URL)

        var description: String {
            switch self {
            case .missingConfiguration(let configuration):
                "Missing required GraphQL code generation configuration: \(configuration.path)"
            case .unsupportedOutputDirectory(let category):
                "Build plugins choose generated output directories; remove output.\(category).directory."
            case .unsupportedSchemaSource(let source):
                "Build plugins require a relative local schema file: \(source)"
            }
        }
    }

    func createBuildCommands(
        context: PluginContext,
        target: any Target,
    ) async throws -> [Command] {
        let configurationURL = try target.configurationURL()
        let configuration = try ExecutableConfigurationFile.at(configurationURL)
        try configuration.validateForBuildPlugin()
        let schemaURL = try configuration.resolveSchemaURL(relativeTo: target.directoryURL)
        let documentDirectories = try configuration.resolveDocumentDirectories(relativeTo: target.directoryURL)
        let documents = try DocumentScanner(directories: documentDirectories).scan(
            excluding: schemaURL,
            requiringUniqueFilenames: true,
        )
        let executable = try context.tool(named: "graphql-codegen").url
        let documentOutputs = documents
            .map(context.outputDocumentURL(for:))
            .sorted { $0.path < $1.path }
        return [
            .buildCommand(
                displayName: "Generate GraphQL sources for \(target.name)",
                executable: executable,
                arguments: [
                    "--file-configuration",
                    configurationURL.path,
                    "--output-directory",
                    context.pluginWorkDirectoryURL.path,
                ],
                inputFiles: [configurationURL, schemaURL] + documents.map(\.url),
                outputFiles: [context.outputSchemaURL, context.outputSupportURL] + documentOutputs,
            ),
        ]
    }
}

extension Target {
    fileprivate func configurationURL() throws -> URL {
        let configurationURL = directoryURL.appending(
            path: "graphql-codegen.json",
            directoryHint: .notDirectory,
        )
        guard FileManager.default.fileExists(atPath: configurationURL.path) else {
            throw GraphQLCodegenPlugin.PluginError.missingConfiguration(configurationURL)
        }
        return configurationURL
    }
}

extension ExecutableConfigurationFile {
    fileprivate func validateForBuildPlugin() throws {
        guard input.schemaSource.scheme == nil else {
            throw GraphQLCodegenPlugin.PluginError.unsupportedSchemaSource(input.schemaSource)
        }
        if output.schema.directory != nil {
            throw GraphQLCodegenPlugin.PluginError.unsupportedOutputDirectory("schema")
        }
        if output.documents?.directory != nil {
            throw GraphQLCodegenPlugin.PluginError.unsupportedOutputDirectory("documents")
        }
        if output.support.directory != nil {
            throw GraphQLCodegenPlugin.PluginError.unsupportedOutputDirectory("support")
        }
    }
}

extension PluginContext {
    fileprivate var outputSchemaURL: URL {
        pluginWorkDirectoryURL.appending(path: "Schema.swift", directoryHint: .notDirectory)
    }

    fileprivate var outputSupportURL: URL {
        pluginWorkDirectoryURL.appending(path: "Support.swift", directoryHint: .notDirectory)
    }

    fileprivate func outputDocumentURL(for document: DocumentScanner.DocumentFile) -> URL {
        pluginWorkDirectoryURL.appending(
            path: document.relativePath + ".swift",
            directoryHint: .notDirectory,
        )
    }
}
