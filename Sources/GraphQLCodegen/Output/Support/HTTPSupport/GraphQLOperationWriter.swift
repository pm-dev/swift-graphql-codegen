struct GraphQLOperationWriter: SupportOutput {
    let configuration: Configuration
    let plan: HTTPGenerationPlan

    var topLevelTypeNames: [SwiftTypeIdentifier] {
        protocols.map { SwiftTypeIdentifier(swiftName: $0.name) }
    }

    var source: String {
        var sections = protocols.map { declaration in
            let header = "\(accessLevel)protocol \(declaration.name): \(declaration.parent)"
            var requirements = declaration.name == "GraphQLOperation" ? commonRequirements : []
            if declaration.name == plan.identifierScope?.name {
                requirements.append(
                    plan.retry != nil
                        ? "/// Lowercase SHA-256 hex digest of the exact UTF-8 bytes of the operation document."
                        : "/// The identifier for this operation in the server's registered manifest.",
                )
                requirements.append("static var operationIdentifier: \(types[.string]) { get }")
            }
            guard !requirements.isEmpty else { return header + " {}" }
            return """
            \(header) {
            \(requirements.joined(separator: "\n").indented())
            }
            """
        }
        let configureDecoder = "(\(types[.jsonDecoder])) -> \(types[.void]) = { _ in }"
        let decodingContext = plan.requiresResponseDecodingContext
            ? "\n        decoder.userInfo[.graphQLResponseDecodingContext] = responseDecodingContext"
            : ""
        sections.append("""
        extension GraphQLOperation {
            \(accessLevel)var requestVariables: AnyEncodable? {
                let value: AnyEncodable = AnyEncodable(variables)
                return value
            }

            /// Decodes the JSON for this operation’s `Data` model.
            ///
            /// Use the original variable values to restore conditional fields and fragments.
            /// Clients with HTTP transport can use `GraphQLRequest.defaultDecoder` for a full response.
            ///
            /// - Parameters:
            ///   - data: The JSON object under the response’s `data` key or a saved encoding of that model.
            ///   - configureDecoder: Configures a fresh decoder before the operation supplies its decoding context.
            \(accessLevel)func response(
                from data: \(types.qualifiedName("Data", in: "Foundation")),
                configureDecoder: \(configureDecoder)
            ) throws -> Self.Data {
                try responseDecoder(configureDecoder).decode(Self.Data.self, from: data)
            }

            fileprivate func responseDecoder(_ configure: \(configureDecoder)) -> \(types[.jsonDecoder]) {
                let decoder = \(types[.jsonDecoder])()
                configure(decoder)\(decodingContext)
                return decoder
            }
        }

        extension GraphQLOperation where Variables == \(types[.never])? {
            \(accessLevel)var requestVariables: AnyEncodable? { nil }
        }
        """)
        if plan.hashesAtRuntime, let owner = plan.identifierScope?.name {
            sections.append("""
            extension \(owner) {
                \(accessLevel)static func computeOperationIdentifier(for document: \(types[.string])) -> \(types[.string]) {
                    \(types.qualifiedName("SHA256", in: "CryptoKit")).hash(data: \(types[.array])(document.utf8))
                        .map { \(types[.string])(format: "%02x", $0) }
                        .joined()
                }
            }
            """)
        }
        if plan.requiresResponseDecodingContext {
            sections.append("""
            extension GraphQLOperation {
                \(accessLevel)var responseDecodingContext: GraphQLResponseDecodingContext {
                    GraphQLResponseDecodingContext(directiveVariables: [:])
                }
            }
            """)
        }
        return sections.joined(separator: "\n\n")
    }

    private var protocols: [(name: String, parent: String)] {
        [
            ("GraphQLOperation", types[.sendable]),
            ("GraphQLSingleResponseOperation", "GraphQLOperation"),
            ("GraphQLQuery", "GraphQLSingleResponseOperation"),
            ("GraphQLMutation", "GraphQLSingleResponseOperation"),
            ("GraphQLSubscription", "GraphQLOperation"),
        ]
    }

    private var commonRequirements: [String] {
        var members = ["associatedtype Data: \(types[.decodable]), \(types[.sendable])"]
        members.append("static var operationName: \(types[.string])? { get }")
        if !plan.registeredOnly {
            members.append("static var document: \(types[.string]) { get }")
        }
        members.append("associatedtype Variables: \(types[.encodable]), \(types[.sendable])")
        members.append("var variables: Variables { get }")
        members.append("var requestVariables: AnyEncodable? { get }")
        if plan.requiresResponseDecodingContext {
            members.append("var responseDecodingContext: GraphQLResponseDecodingContext { get }")
        }
        members.append("var extensions: [\(types[.string]): AnyEncodable]? { get }")
        return members
    }
}
