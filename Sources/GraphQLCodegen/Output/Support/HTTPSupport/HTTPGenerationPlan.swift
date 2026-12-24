/// Networking is generated only for operation kinds that the client can execute.
struct HTTPGenerationPlan: Sendable {
    enum EntryPoint {
        case query
        case operation(constraint: String)
        case subscription(usesMethod: Bool)
        case singleResponse(constraint: String)

        var name: String {
            switch self {
            case .query: "query"
            case .operation: "operation"
            case .subscription: "subscription"
            case .singleResponse: "singleResponse"
            }
        }

        var constraint: String {
            switch self {
            case .query: GraphQLAST.OperationType.query.protocolName
            case .subscription: GraphQLAST.OperationType.subscription.protocolName
            case .operation(let name), .singleResponse(let name): name
            }
        }

        var usesMethod: Bool {
            switch self {
            case .query, .singleResponse: true
            case .operation: false
            case .subscription(let usesMethod): usesMethod
            }
        }

        var isSubscription: Bool {
            if case .subscription = self { return true }
            return false
        }

        var isSharedInitializer: Bool {
            if case .singleResponse = self { return true }
            return false
        }
    }

    enum Persistence: Equatable {
        case document
        case automatic(Retry, Generation)
        case registeredOnly(Generation)
        case registeredOrDocument(Generation)

        typealias Generation = Configuration.Output.Support.HTTPSupport.PersistedOperations.OperationIdentifierGeneration

        var retry: Retry? {
            guard case .automatic(let retry, _) = self else { return nil }
            return retry
        }
    }

    enum Retry {
        case post
        case method
    }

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
    let operationProtocol: String
    let singleResponseProtocol: String?
    let entryPoints: [EntryPoint]
    let persistence: Persistence
    let identifierScope: (name: String, kinds: Set<GraphQLAST.OperationType>)?
    let requiresResponseDecodingContext: Bool

    var usesGET: Bool { entryPoints.contains(where: \.usesMethod) }
    var usesRequestFactory: Bool { retry == nil && entryPoints.count > 1 }
    var includesSubscriptions: Bool { kinds.contains(.subscription) }

    var refinements: [(name: String, parent: String)] {
        guard kinds.count > 1 else { return [] }
        var result: [(String, String)] = []
        var singleParent = operationProtocol
        if let singleResponseProtocol, kinds.count == 3 {
            result.append((singleResponseProtocol, operationProtocol))
            singleParent = singleResponseProtocol
        }
        for kind in [GraphQLAST.OperationType.query, .mutation, .subscription] where kinds.contains(kind) {
            result.append((kind.protocolName, kind == .subscription ? operationProtocol : singleParent))
        }
        return result
    }

    var sharesSingleResponseInitializer: Bool {
        entryPoints.contains(where: \.isSharedInitializer)
    }

    var retry: Retry? { persistence.retry }

    var hashesAtRuntime: Bool {
        switch persistence {
        case .document: false
        case .automatic(_, let generation), .registeredOnly(let generation), .registeredOrDocument(let generation):
            generation == .runtime
        }
    }

    var includesDocument: Bool { persistence != .registeredOnly(.codegen) }

    var registeredOnly: Bool {
        if case .registeredOnly = persistence { return true }
        return false
    }

    var allowsUnregisteredOperations: Bool {
        if case .registeredOrDocument = persistence { return true }
        return false
    }

    init?(configuration: Configuration, documents: ResolvedDocuments) throws {
        guard let http = configuration.output.support.HTTPSupport else { return nil }
        let operations = documents.operations.filter {
            $0.kind != .subscription || http.subscriptionSupport
        }
        guard let first = operations.first else { return nil }
        try Self.validate(
            configuration.output.documents.operations,
            hasVariables: operations.contains(where: \.hasVariables),
        )
        let kinds = Set(operations.map(\.kind))
        let single = kinds.subtracting([.subscription])
        let root = kinds.count == 1 ? first.kind.protocolName : "GraphQLOperation"
        let singleResponse: String?
        if single == kinds {
            singleResponse = root
        } else if single.count == 2 {
            singleResponse = "GraphQLSingleResponseOperation"
        } else {
            singleResponse = single.first?.protocolName
        }

        let getQueries = http.enableGETQueries && kinds.contains(.query)
        let persistence: Persistence = switch http.persistedOperations {
        case .none: .document
        case .automatic(let generation):
            single.isEmpty ? .document : .automatic(getQueries ? .method : .post, generation)
        case .registered(false, let generation): .registeredOnly(generation)
        case .registered(true, let generation): .registeredOrDocument(generation)
        }

        var entries: [EntryPoint] = []
        if getQueries {
            entries.append(.query)
        }
        if let singleResponse, !getQueries || kinds.contains(.mutation) {
            let constraint = getQueries ? GraphQLAST.OperationType.mutation.protocolName : singleResponse
            entries.append(.operation(constraint: constraint))
            if persistence.retry == .method {
                entries.append(.singleResponse(constraint: singleResponse))
            }
        }
        if kinds.contains(.subscription) {
            entries.append(.subscription(usesMethod: http.enableGETQueries))
        }
        self.persistence = persistence
        self.identifierScope = switch persistence {
        case .document: nil
        case .automatic: singleResponse.map { ($0, single) }
        case .registeredOnly, .registeredOrDocument: (root, kinds)
        }
        self.kinds = kinds
        self.operationProtocol = root
        self.singleResponseProtocol = singleResponse
        self.entryPoints = entries
        // Handwritten operations can reuse any generated response, including a disabled subscription's.
        self.requiresResponseDecodingContext = documents.decodingRequirements.directiveVariables
    }
}

extension GraphQLAST.OperationType {
    var protocolName: String {
        switch self {
        case .query: "GraphQLQuery"
        case .mutation: "GraphQLMutation"
        case .subscription: "GraphQLSubscription"
        }
    }
}
