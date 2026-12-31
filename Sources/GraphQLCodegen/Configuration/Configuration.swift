import Foundation

/// The schema, operations and Swift output settings for a code generation run.
public struct Configuration: Sendable {
    /// Combines GraphQL inputs with Swift output settings.
    public static func configuration(
        input: Input,
        output: Output,
    ) -> Configuration {
        Configuration(
            input: input,
            output: output,
        )
    }

    public var input: Input
    public var output: Output

    func validate() throws {
        if case .spaces(let count) = output.indentation, count < 0 {
            throw Codegen.Error(description: "The indentation space count must not be negative.")
        }
        switch input.schemaSource {
        case .JSONSchemaFile(let url):
            try verifyLocalURL(
                url,
                expectedExtension: ["json"],
                parameter: "JSONSchemaFile",
                configuration: "schema source",
            )
        case .SDLSchemaFile(let url):
            try verifyLocalURL(
                url,
                expectedExtension: ["graphql", "graphqls", "sdl"],
                parameter: "SDLSchemaFile",
                configuration: "schema source",
            )
        case .introspectionEndpoint: break
        }
    }

    private func verifyLocalURL(
        _ url: URL,
        expectedExtension possibleExtensions: [String],
        parameter: String,
        configuration: String,
    ) throws {
        guard url.isFileURL else {
            throw Codegen.Error(description: """
            The "\(parameter)" URL used in the \(configuration) configuration must be a local file.
            \(url)
            """)
        }
        if possibleExtensions.contains(url.pathExtension.lowercased()) { return }
        throw Codegen.Error(description: """
        The "\(parameter)" URL used in the \(configuration) configuration must have one of these extensions: \(possibleExtensions).
        \(url)
        """)
    }
}
