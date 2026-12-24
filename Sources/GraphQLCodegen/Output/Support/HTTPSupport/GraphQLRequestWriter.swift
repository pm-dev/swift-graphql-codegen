struct GraphQLRequestWriter: SupportOutput {
    private typealias EntryPoint = HTTPGenerationPlan.EntryPoint

    let plan: HTTPGenerationPlan
    let configuration: Configuration
    let topLevelTypeNames = [SwiftTypeIdentifier(swiftName: "GraphQLRequest")]

    var source: String {
        var members = [
            """
            /// Customize headers, timeouts, or other options before sending.
            \(accessLevel)var urlRequest: \(types[.urlRequest])
            \(accessLevel)let operation: Operation
            """,
        ]
        if let retry = plan.retry {
            members.append(
                retry == .method
                    ? "private let retry: (endpoint: \(types[.url]), method: Method)?"
                    : "private let retry: HTTPBodyEncoder?",
            )
        }
        if plan.usesGET {
            members.append(method)
            if plan.retry == .method {
                members.append("""
                \(accessLevel)enum AutomaticPersistedOperations {
                    case disabled
                    case enabled(retryWith: Method = .post())

                    fileprivate var retryMethod: Method? {
                        switch self {
                        case .disabled: nil
                        case .enabled(let method): method
                        }
                    }
                }
                """)
            }
        }
        members.append(contentsOf: plan.entryPoints.map(initializer))
        if let retry = plan.retry, let constraint = plan.singleResponseProtocol {
            members.append(retryRequest(retry, constraint: constraint))
            members.append(encoder)
        } else if plan.usesRequestFactory {
            members.append(requestFactory)
        }
        return """
        \(accessLevel)struct GraphQLRequest<Operation: \(plan.operationProtocol)> {
        \(members.joined(separator: "\n\n").indented())
        \(defaultDecoderDeclaration())
        }
        """
    }

    private var method: String {
        """
        \(accessLevel)enum Method {
            case get(URLQueryEncoder = DefaultURLQueryEncoder())
            case post(HTTPBodyEncoder = JSONBodyEncoder())
        }
        """
    }

    private var post: String {
        """
        request.httpMethod = "POST"
        request.httpBody = try bodyEncoder.encode(payload)
        request.setValue(bodyEncoder.contentType, forHTTPHeaderField: "Content-Type")
        """
    }

    private var encoderParameter: String {
        plan.usesGET ? "method: Method" : "bodyEncoder: HTTPBodyEncoder"
    }

    private var encodePayload: String {
        guard plan.usesGET else { return post }
        return """
        switch method {
        case .get(let queryEncoder):
        \(get.indented())
        case .post(let bodyEncoder):
        \(post.indented())
        }
        """
    }

    private var encoder: String {
        """
        private static func encode(
            _ payload: GraphQLRequestPayload,
            using \(encoderParameter),
            into request: inout \(types[.urlRequest])
        ) throws {
        \(encodePayload.indented())
        }
        """
    }

    private var requestFactory: String {
        """
        private static func makeURLRequest(
            _ payload: GraphQLRequestPayload,
            endpoint: \(types[.url]),
            using \(encoderParameter),
            accept: \(types[.string])
        ) throws -> \(types[.urlRequest]) {
        \(makeRequest(encoding: encodePayload, accept: "accept").indented())
            return request
        }
        """
    }

    private var get: String {
        let endpoint = plan.retry == nil ? "" : "let endpoint = request.url,\n      "
        let clearBody = plan.retry == .method ? """

        request.httpBody = nil
        request.setValue(nil, forHTTPHeaderField: "Content-Type")
        """ : ""
        return """
        guard \(endpoint)var components = \(types[.urlComponents])(url: endpoint, resolvingAgainstBaseURL: false) else {
            throw \(types[.urlError])(.badURL)
        }
        let query = try queryEncoder.encode(payload).map(\\.percentEncoded).joined(separator: "&")
        if let existing = components.percentEncodedQuery, !existing.isEmpty {
            components.percentEncodedQuery = existing + "&" + query
        } else {
            components.percentEncodedQuery = query
        }
        guard let encodedURL = components.url else { throw \(types[.urlError])(.badURL) }
        request.url = encodedURL
        request.httpMethod = "GET"\(clearBody)
        """
    }

    private func makeRequest(encoding: String, accept: String) -> String {
        """
        var request = \(types[.urlRequest])(url: endpoint)
        \(encoding)
        request.setValue(\(accept), forHTTPHeaderField: "Accept")
        """
    }

    private func constraintClause(_ name: String) -> String {
        name == plan.operationProtocol ? "" : " where Operation: \(name)"
    }

    private func retryRequest(_ retry: HTTPGenerationPlan.Retry, constraint: String) -> String {
        let resetURL = retry == .method ? "\n    request.url = retry.endpoint" : ""
        let encoder = retry == .method ? "retry.method" : postArgument("retry")
        return """
        func persistedOperationRetry() throws -> \(types[.urlRequest])?\(constraintClause(constraint)) {
            guard let retry else { return nil }
            let payload = GraphQLRequestPayload(operation, mode: .hashAndDocument)
            var request = urlRequest\(resetURL)
            try Self.encode(payload, using: \(encoder), into: &request)
            return request
        }
        """
    }

    private func postArgument(_ encoder: String) -> String {
        plan.usesGET ? ".post(\(encoder))" : encoder
    }

    private func initializer(for entry: EntryPoint) -> String {
        let name = entry.name
        let shared = entry.isSharedInitializer
        let access = shared ? "private " : accessLevel
        var parameters = ["\(name): Operation", "endpoint: \(types[.url])"]
        if shared {
            parameters += [
                "method: Method",
                "retryMethod: Method?",
                "accept: \(types[.string])",
            ]
        } else {
            parameters.append(entry.usesMethod ? "method: Method = .get()" : "bodyEncoder: HTTPBodyEncoder = JSONBodyEncoder()")
            if plan.retry != nil && !entry.isSubscription {
                parameters.append(
                    entry.usesMethod
                        ? "automaticPersistedOperations: AutomaticPersistedOperations = .enabled()"
                        : "automaticPersistedOperations: \(types[.bool]) = true",
                )
            } else if plan.allowsUnregisteredOperations {
                parameters.append("useRegisteredOperation: \(types[.bool]) = true")
            }
            if !entry.isSubscription {
                parameters.append("accept: \(types[.string]) = \"application/graphql-response+json, application/json;q=0.9\"")
            }
        }
        return """
        \(access)init(
        \(parameters.joined(separator: ",\n").indented())
        ) throws\(constraintClause(entry.constraint)) {
        \(initializerBody(for: entry).indented())
        }
        """
    }

    private func initializerBody(for entry: EntryPoint) -> String {
        let name = entry.name
        let encoder = entry.usesMethod ? "method" : postArgument("bodyEncoder")
        if plan.sharesSingleResponseInitializer && !entry.isSubscription && !entry.isSharedInitializer {
            let setup = entry.usesMethod ? "" : "let method = Method.post(bodyEncoder)\n"
            let retryMethod = entry.usesMethod
                ? "automaticPersistedOperations.retryMethod"
                : "automaticPersistedOperations ? method : nil"
            return """
            \(setup)try self.init(
                singleResponse: \(name),
                endpoint: endpoint,
                method: method,
                retryMethod: \(retryMethod),
                accept: accept
            )
            """
        }

        var body = ["self.operation = \(name)"]
        var arguments = name
        if let retry = plan.retry {
            if entry.isSubscription {
                body.append("self.retry = nil")
            } else {
                switch retry {
                case .method:
                    let method = entry.isSharedInitializer ? "retryMethod" : "automaticPersistedOperations.retryMethod"
                    body.append("self.retry = \(method).map { (endpoint, $0) }")
                case .post:
                    body.append("self.retry = automaticPersistedOperations ? bodyEncoder : nil")
                }
                arguments += ", mode: retry == nil ? .document : .hashOnly"
            }
        } else if plan.allowsUnregisteredOperations {
            arguments += ", useRegisteredOperation: useRegisteredOperation"
        }
        body.append("let payload = GraphQLRequestPayload(\(arguments))")
        let accept = entry.isSubscription ? "\"text/event-stream\"" : "accept"
        if plan.usesRequestFactory {
            body.append("""
            self.urlRequest = try Self.makeURLRequest(payload, endpoint: endpoint, using: \(encoder), accept: \(accept))
            """)
        } else {
            let encoding = plan.retry == nil ? encodePayload : "try Self.encode(payload, using: \(encoder), into: &request)"
            body.append(makeRequest(encoding: encoding, accept: accept))
            body.append("self.urlRequest = request")
        }
        return body.joined(separator: "\n")
    }

    private func defaultDecoderDeclaration() -> String {
        let decoderBody =
            if plan.requiresResponseDecodingContext {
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
