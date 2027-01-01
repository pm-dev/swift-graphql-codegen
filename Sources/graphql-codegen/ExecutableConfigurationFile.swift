import Foundation

/// The JSON representation accepted by the `graphql-codegen` executable.
///
/// ```json
/// {
///   "input": {
///     "schemaSource": "schema.graphqls",
///     "documentDirectories": ["GraphQL"]
///   },
///   "output": {
///     "schema": { "directory": "Generated/Schema" },
///     "documents": { "directory": "Generated/Documents" },
///     "support": {
///       "directory": "Generated/Support",
///       "httpSupport": {
///         "persistedOperations": {
///           "strategy": "registered",
///           "allowUnregisteredOperations": true
///         }
///       }
///     }
///   }
/// }
/// ```
///
/// All file and directory URLs must be relative to the directory containing the configuration file.
/// Remote introspection endpoints use absolute HTTP or HTTPS URLs.
/// HTTP requests include the full document by default. Set `httpSupport.persistedOperations.strategy`
/// to `"automatic"` for servers that support automatic persisted queries or `"registered"` for registered operations.
/// Set `httpSupport.enabled` to `false` to disable HTTP support.
struct ExecutableConfigurationFile: Codable, Sendable {
    struct Input: Codable, Sendable {
        let schemaSource: URL
        let schemaHeaders: [String: String]?
        let documentDirectories: [URL]
        let deprecationPolicy: String?
    }

    struct Output: Codable, Sendable {
        struct Indentation: Codable, Sendable {
            enum Style: String, Codable, Sendable {
                case spaces
                case tab
            }

            let style: Style
            let count: Int?
        }

        struct Schema: Codable, Sendable {
            struct InputObjects: Codable, Sendable {
                let immutable: Bool?
                let conformances: [String]?
            }

            struct Scalars: Codable, Sendable {
                struct Scalar: Codable, Sendable {
                    struct Module: Codable, Sendable {
                        let name: String
                        let prefix: Bool?
                    }

                    let typeName: String
                    let module: Module?
                }

                let integerType: String?
                let scalarMapping: [String: Scalar]?
            }

            struct Enums: Codable, Sendable {
                struct CaseConversion: Codable, Sendable {
                    let from: String
                    let to: String
                }

                let conformances: [String]?
                let caseConversion: CaseConversion?
            }

            let directory: URL?
            let header: String?
            let includeHeader: Bool?
            let importedModules: [String]?
            let scalars: Scalars?
            let enums: Enums?
            let inputObjects: InputObjects?
            let accessLevel: String?
        }

        struct Documents: Codable, Sendable {
            struct Operations: Codable, Sendable {
                struct Variables: Codable, Sendable {
                    let conformances: [String]?
                }

                let minifyDocument: Bool?
                let conformances: [String]?
                let variables: Variables?
            }

            let directory: URL?
            let header: String?
            let includeHeader: Bool?
            let importedModules: [String]?
            let operations: Operations?
            let fragmentMode: String?
            let modelConformances: [String]?
            let accessLevel: String?
        }

        struct Support: Codable, Sendable {
            struct HTTPSupport: Codable, Sendable {
                struct PersistedOperations: Codable, Sendable {
                    enum Strategy: String, Codable, Sendable {
                        case automatic
                        case registered
                        case disabled
                    }

                    let strategy: Strategy
                    let allowUnregisteredOperations: Bool?
                    let operationIdentifierGeneration: String?
                }

                let enabled: Bool?
                let enableGETQueries: Bool?
                let persistedOperations: PersistedOperations?
                let subscriptionSupport: Bool?
            }

            let directory: URL?
            let header: String?
            let includeHeader: Bool?
            let accessLevel: String?
            let httpSupport: HTTPSupport?
        }

        let indentation: Indentation?
        let schema: Schema
        let documents: Documents?
        let support: Support
    }

    let input: Input
    let output: Output
}

extension ExecutableConfigurationFile {
    struct ConfigurationError: Swift.Error, CustomStringConvertible {
        let description: String
    }

    static func at(_ url: URL) throws -> Self {
        try Self(json: Data(contentsOf: url))
    }

    private static func validateKeys(in input: Any, against encoded: Any, path: [String]) throws {
        guard let input = input as? [String: Any], let encoded = encoded as? [String: Any] else { return }
        let entries = input.sorted { $0.key < $1.key }
        for (key, value) in entries where !(value is NSNull) {
            let keyPath = path + [key]
            guard let knownValue = encoded[key] else {
                let option = keyPath.joined(separator: ".")
                throw ConfigurationError(description: "Unknown configuration option: \(option)")
            }
            try validateKeys(in: value, against: knownValue, path: keyPath)
        }
    }

    init(json: Data) throws {
        self = try JSONDecoder().decode(Self.self, from: json)
        // Synthesized Codable drops unknown keys on decode and omits nil properties on encode.
        let encoded = try JSONEncoder().encode(self)
        let original = try JSONSerialization.jsonObject(with: json)
        let recognized = try JSONSerialization.jsonObject(with: encoded)
        try Self.validateKeys(in: original, against: recognized, path: [])
    }

    func resolveSchemaURL(relativeTo directory: URL) throws -> URL {
        try resolveRelativeURL(
            input.schemaSource,
            relativeTo: directory,
            parameter: "schemaSource",
            directoryHint: .notDirectory,
        )
    }

    func resolveDocumentDirectories(relativeTo directory: URL) throws -> [URL] {
        try input.documentDirectories.map {
            try resolveRelativeURL(
                $0,
                relativeTo: directory,
                parameter: "documentDirectories",
                directoryHint: .isDirectory,
            )
        }
    }

    func resolveRelativeURL(
        _ url: URL,
        relativeTo directory: URL,
        parameter: String,
        directoryHint: URL.DirectoryHint,
    ) throws -> URL {
        guard url.scheme == nil, !url.path.hasPrefix("/") else {
            throw ConfigurationError(description: "\(parameter) must be relative to the configuration file: \(url)")
        }
        return directory.appending(path: url.path, directoryHint: directoryHint).standardizedFileURL
    }
}
