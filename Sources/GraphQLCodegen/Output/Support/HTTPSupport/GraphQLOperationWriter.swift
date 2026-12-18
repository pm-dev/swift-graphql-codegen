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
            if declaration.name == identifierOwner {
                requirements.append(
                    plan.automatic
                        ? "/// Lowercase SHA-256 hex digest of the exact UTF-8 bytes of the operation document."
                        : "/// The identifier for this operation in the server's registered manifest."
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
        sections.append("""
        extension GraphQLOperation {
            \(accessLevel)var requestVariables: AnyEncodable? {
                let value: AnyEncodable = AnyEncodable(variables)
                return value
            }
        }

        extension GraphQLOperation where Variables == \(types[.never])? {
            \(accessLevel)var requestVariables: AnyEncodable? { nil }
        }
        """)
        if plan.hashesAtRuntime, let owner = identifierOwner {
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
        var result = [("GraphQLOperation", types[.sendable])]
        let shared = plan.kinds.contains(.query) && plan.kinds.contains(.mutation)
        let parent = shared ? plan.singleResponseProtocol : "GraphQLOperation"
        if shared { result.append((parent, "GraphQLOperation")) }
        if plan.kinds.contains(.query) { result.append(("GraphQLQuery", parent)) }
        if plan.kinds.contains(.mutation) { result.append(("GraphQLMutation", parent)) }
        if plan.includesSubscriptions { result.append(("GraphQLSubscription", "GraphQLOperation")) }
        return result
    }

    private var identifierOwner: String? {
        switch plan.persistence {
        case .none: nil
        case .automatic: plan.singleResponseProtocol
        case .registered: "GraphQLOperation"
        }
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
