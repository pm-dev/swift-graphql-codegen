struct GraphQLRequestWriter: SupportOutput {
    private enum EntryPoint: String {
        case operation
        case query
        case subscription

        var constraint: String {
            switch self {
            case .operation: "GraphQLSingleResponseOperation"
            case .query: "GraphQLQuery"
            case .subscription: "GraphQLSubscription"
            }
        }
    }

    let plan: HTTPGenerationPlan
    let configuration: Configuration
    let requiresResponseDecodingContext: Bool
    let topLevelTypeNames = [SwiftTypeIdentifier(swiftName: "GraphQLRequest")]

    var source: String {
        var members = [
            """
            /// Customize headers, timeouts, or other options before sending.
            \(accessLevel)var urlRequest: \(types[.urlRequest])
            \(accessLevel)let operation: Operation
            """,
        ]
        if plan.automatic {
            members.append(
                plan.enablesGETQueries
                    ? "private let retry: (endpoint: \(types[.url]), method: Method)?"
                    : "private let retry: HTTPBodyEncoder?"
            )
        }
        if plan.enablesGETQueries {
            members.append(method)
            if plan.automatic {
                members.append("""
                \(accessLevel)enum AutomaticPersistedOperations {
                    case disabled
                    case enabled(retryWith: Method = .post())
                }
                """)
            }
            members.append(initializer(for: .query))
        }
        members.append(initializer(for: .operation))
        if plan.includesSubscriptions {
            members.append(initializer(for: .subscription))
        }
        if plan.automatic { members.append(retryRequest) }
        if needsSharedEncoder {
            members.append(encoder)
        }
        return """
        \(accessLevel)struct GraphQLRequest<Operation: GraphQLOperation> {
        \(members.joined(separator: "\n\n").indented())
        \(defaultDecoderDeclaration())
        }
        """
    }

    private var retryRequest: String {
        let resetURL = plan.enablesGETQueries ? "\n    request.url = retry.endpoint" : ""
        let encoder = plan.enablesGETQueries ? "retry.method" : "retry"
        return """
        func persistedOperationRetry() throws -> \(types[.urlRequest])? where Operation: GraphQLSingleResponseOperation {
            guard let retry else { return nil }
            let payload = GraphQLRequestPayload(operation, phase: .retry)
            var request = urlRequest\(resetURL)
            try Self.encode(payload, using: \(encoder), into: &request)
            return request
        }
        """
    }

    private var needsSharedEncoder: Bool {
        plan.enablesGETQueries || plan.automatic || plan.includesSubscriptions
    }

    private var method: String {
        """
        \(accessLevel)enum Method {
            case get(URLQueryEncoder = DefaultURLQueryEncoder())
            case post(HTTPBodyEncoder = JSONBodyEncoder())
        }
        """
    }

    private var postArgument: String {
        plan.enablesGETQueries ? ".post(bodyEncoder)" : "bodyEncoder"
    }

    private var post: String {
        """
        request.httpMethod = "POST"
        request.httpBody = try bodyEncoder.encode(payload)
        request.setValue(bodyEncoder.contentType, forHTTPHeaderField: "Content-Type")
        """
    }

    private var encoder: String {
        let parameter = plan.enablesGETQueries ? "method: Method" : "bodyEncoder: HTTPBodyEncoder"
        let implementation = plan.enablesGETQueries ? """
        switch method {
        case .get(let queryEncoder):
        \(get.indented())
        case .post(let bodyEncoder):
        \(post.indented())
        }
        """ : post
        return """
        private static func encode(
            _ payload: GraphQLRequestPayload,
            using \(parameter),
            into request: inout \(types[.urlRequest])
        ) throws {
        \(implementation.indented())
        }
        """
    }

    private var get: String {
        let clearBody = plan.automatic ? """

        request.httpBody = nil
        request.setValue(nil, forHTTPHeaderField: "Content-Type")
        """ : ""
        return """
        var components = \(types[.urlComponents])(url: request.url!, resolvingAgainstBaseURL: false)!
        let query = try queryEncoder.encode(payload).map(\\.percentEncoded).joined(separator: "&")
        if let existing = components.percentEncodedQuery, !existing.isEmpty {
            components.percentEncodedQuery = existing + "&" + query
        } else {
            components.percentEncodedQuery = query
        }
        request.url = components.url!
        request.httpMethod = "GET"\(clearBody)
        """
    }

    private func initializer(for entry: EntryPoint) -> String {
        let name = entry.rawValue
        let usesMethod = plan.enablesGETQueries && entry != .operation
        var parameters = [
            "\(name): Operation",
            "endpoint: \(types[.url])",
            usesMethod ? "method: Method = .get()" : "bodyEncoder: HTTPBodyEncoder = JSONBodyEncoder()",
        ]
        var body = ["self.operation = \(name)"]
        var payload = "GraphQLRequestPayload(\(name))"
        if plan.automatic {
            if entry == .subscription {
                payload = "GraphQLRequestPayload(subscription, phase: nil)"
                body.append("self.retry = nil")
            } else {
                if usesMethod {
                    parameters.append("automaticPersistedOperations: AutomaticPersistedOperations = .enabled()")
                    body.append("""
                    if case .enabled(let retryMethod) = automaticPersistedOperations {
                        self.retry = (endpoint, retryMethod)
                    } else {
                        self.retry = nil
                    }
                    """)
                } else {
                    parameters.append("automaticPersistedOperations: \(types[.bool]) = true")
                    let retry = plan.enablesGETQueries ? "(endpoint, .post(bodyEncoder))" : "bodyEncoder"
                    body.append("self.retry = automaticPersistedOperations ? \(retry) : nil")
                }
                payload = "GraphQLRequestPayload(\(name), phase: retry == nil ? nil : .initial)"
            }
        } else if plan.allowsUnregisteredOperations {
            parameters.append("useRegisteredOperation: \(types[.bool]) = true")
            payload = "GraphQLRequestPayload(\(name), useRegisteredOperation: useRegisteredOperation)"
        }

        let accept: String
        if entry == .subscription {
            accept = "\"text/event-stream\""
        } else {
            parameters.append("accept: \(types[.string]) = \"application/graphql-response+json, application/json;q=0.9\"")
            accept = "accept"
        }
        body.append("let payload = \(payload)")
        body.append("var request = \(types[.urlRequest])(url: endpoint)")
        if needsSharedEncoder {
            body.append("try Self.encode(payload, using: \(usesMethod ? "method" : postArgument), into: &request)")
        } else {
            body.append(post)
        }
        body.append("request.setValue(\(accept), forHTTPHeaderField: \"Accept\")")
        body.append("self.urlRequest = request")
        return """
        \(accessLevel)init(
        \(parameters.joined(separator: ",\n").indented())
        ) throws where Operation: \(entry.constraint) {
        \(body.joined(separator: "\n").indented())
        }
        """
    }

    private func defaultDecoderDeclaration() -> String {
        let decoderBody =
            if requiresResponseDecodingContext {
                """
                        { operation, data in
                            let decoder = \(types[.jsonDecoder])()
                            decoder.userInfo[.graphQLResponseDecodingContext] = operation.responseDecodingContext
                            return try decoder.decode(GraphQLResponse<Operation.Data>.self, from: data)
                        }
                """
            } else {
                """
                        { _, data in try \(types[.jsonDecoder])().decode(GraphQLResponse<Operation.Data>.self, from: data) }
                """
            }
        return """

            /// The decoding function used by default for an operation and its GraphQL response.
            \(accessLevel)static var defaultDecoder: @Sendable (Operation, \(types[.data])) throws -> GraphQLResponse<Operation.Data> {
        \(decoderBody)
            }
        """
    }
}
