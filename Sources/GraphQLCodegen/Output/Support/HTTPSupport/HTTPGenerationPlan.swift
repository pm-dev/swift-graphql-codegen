/// Networking is generated only for operation kinds that the client can execute.
struct HTTPGenerationPlan: Sendable {
    private static func validate(_ operations: Configuration.Output.Documents.Operations, hasVariables: Bool) throws {
        let responseDataConformances = operations.responseData.conformances.map {
            SwiftConformanceName(source: $0)
        }
        guard responseDataConformances.contains(where: { $0.includesDecodable }),
              responseDataConformances.contains(where: { $0.includesSendable })
        else {
            throw Codegen.Error(description: """
            HTTP support requires output.documents.operations.responseData.conformances to include Decodable and Sendable.
            """)
        }

        guard hasVariables else { return }
        let variableConformances = operations.variables.conformances.map {
            SwiftConformanceName(source: $0)
        }
        guard variableConformances.contains(where: { $0.includesEncodable }),
              variableConformances.contains(where: { $0.includesSendable })
        else {
            throw Codegen.Error(description: """
            HTTP support requires output.documents.operations.variables.conformances to include Encodable and Sendable.
            """)
        }
    }

    let kinds: Set<GraphQLAST.OperationType>
    let usesGET: Bool
    let persistence: Configuration.Output.Support.HTTPSupport.PersistedOperations?
    let requiresResponseDecodingContext: Bool

    var getQueries: Bool { usesGET && kinds.contains(.query) }
    var includesSubscriptions: Bool { kinds.contains(.subscription) }
    var hasSingleResponse: Bool { kinds.contains(.query) || kinds.contains(.mutation) }

    /// Only a client with both queries and mutations needs a common single-response protocol.
    var singleResponseProtocol: String {
        if !kinds.contains(.mutation) { return "GraphQLQuery" }
        if !kinds.contains(.query) { return "GraphQLMutation" }
        return "GraphQLSingleResponseOperation"
    }

    var allowsUnregisteredOperations: Bool {
        if case .registered(true, _) = persistence { return true }
        return false
    }

    var registeredOnly: Bool {
        if case .registered(false, _) = persistence { return true }
        return false
    }

    var hashesAtRuntime: Bool {
        switch persistence {
        case .automatic(.runtime), .registered(_, .runtime): true
        default: false
        }
    }

    var includesDocument: Bool { !registeredOnly || hashesAtRuntime }

    var automatic: Bool {
        if case .automatic = persistence { return true }
        return false
    }

    init?(configuration: Configuration, documents: ResolvedDocuments) throws {
        guard let http = configuration.output.support.HTTPSupport else { return nil }
        let operations = documents.operations.filter {
            $0.operation.ast.operation != .subscription || http.subscriptionSupport
        }
        guard !operations.isEmpty else { return nil }
        try Self.validate(
            configuration.output.documents.operations,
            hasVariables: operations.contains(where: \.hasVariables)
        )
        let kinds = Set(operations.map(\.operation.ast.operation))
        self.kinds = kinds
        self.usesGET = http.enableGETQueries && kinds != [.mutation]
        // Handwritten operations can reuse any generated response, including a disabled subscription's.
        self.requiresResponseDecodingContext = documents.decodingRequirements.directiveVariables
        if case .automatic = http.persistedOperations, kinds == [.subscription] {
            self.persistence = nil
        } else {
            self.persistence = http.persistedOperations
        }
    }

    func needsIdentifier(for kind: GraphQLAST.OperationType) -> Bool {
        switch persistence {
        case .none: false
        case .automatic: kind != .subscription
        case .registered: true
        }
    }
}
