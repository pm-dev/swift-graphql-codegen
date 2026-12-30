struct GraphQLRequestWriter: SupportOutput {
    private typealias EntryPoint = HTTPGenerationPlan.EntryPoint

    let plan: HTTPGenerationPlan
    let configuration: Configuration
    let topLevelTypeNames = [SwiftTypeIdentifier(swiftName: "GraphQLRequest")]

    var source: String {
        var members = [
            """
            /// The encoded request. Use the initializer’s configure closure to customize the request before encoding.
            \(accessLevel)let urlRequest: \(types[.urlRequest])
            \(accessLevel)let operation: Operation
            """,
        ]
        if plan.retry != nil {
            members.append("private let retry: (request: \(types[.urlRequest]), \(encoderParameter))?")
        }
        if plan.usesGET {
            members.append(method)
            if plan.retry == .method {
                members.append("""
                \(accessLevel)enum AutomaticPersistedOperations {
                    case disabled

                    /// By default, retry with the original encoder. The built-in GET encoder
                    /// switches to POST with the same JSON settings to avoid long URLs.
                    case enabled(retryWith: Method? = nil)

                    fileprivate func retryMethod(for method: Method) -> Method? {
                        switch self {
                        case .disabled:
                            return nil
                        case .enabled(let retry?):
                            return retry
                        case .enabled(nil):
                            if case .get(let encoder as DefaultURLQueryEncoder) = method {
                                return .post(encoder.bodyEncoder)
                            }
                            return method
                        }
                    }
                }
                """)
            }
        }
        members.append(contentsOf: plan.entryPoints.map(initializer))
        if plan.retry != nil {
            members.append(retryRequest)
        }
        if usesEncoderHelper {
            members.append(encoder)
        }
        return """
        \(accessLevel)struct GraphQLRequest<Operation: GraphQLOperation> {
        \(members.joined(separator: "\n\n").indented())

            /// Decodes a full GraphQL response, including any errors and extensions.
            /// For the `data` object alone, use the operation’s `response(from:configureDecoder:)`.
            \(accessLevel)static var defaultDecoder: @Sendable (Operation, \(types[.data])) throws -> GraphQLResponse<Operation.Data> {
                { operation, data in
                    try operation.responseDecoder().decode(GraphQLResponse<Operation.Data>.self, from: data)
                }
            }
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

    private var usesEncoderHelper: Bool {
        plan.retry != nil || plan.entryPoints.count > 1
    }

    private var get: String {
        """
        guard let endpoint = request.url,
              var components = \(types[.urlComponents])(url: endpoint, resolvingAgainstBaseURL: false) else {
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
        request.httpMethod = "GET"
        request.httpBody = nil
        request.setValue(nil, forHTTPHeaderField: "Content-Type")
        """
    }

    private var retryRequest: String {
        let encoder = plan.usesGET ? "retry.method" : "retry.bodyEncoder"
        return """
        func persistedOperationRetry() throws -> \(types[.urlRequest])? where Operation: GraphQLSingleResponseOperation {
            guard let retry else { return nil }
            let payload = GraphQLRequestPayload(operation, mode: .hashAndDocument)
            var request = retry.request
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
                "automaticPersistedOperations: AutomaticPersistedOperations",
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
        let configure = "configure: (inout \(types[.urlRequest])) throws -> \(types[.void])"
        parameters.append(shared ? configure : configure + " = { _ in }")
        return """
        \(access)init(
        \(parameters.joined(separator: ",\n").indented())
        ) throws where Operation: \(entry.constraint) {
        \(initializerBody(for: entry).indented())
        }
        """
    }

    private func initializerBody(for entry: EntryPoint) -> String {
        let name = entry.name
        let encoder = entry.usesMethod ? "method" : postArgument("bodyEncoder")
        if plan.sharesSingleResponseInitializer && !entry.isSubscription && !entry.isSharedInitializer {
            let persistence = entry.usesMethod
                ? "automaticPersistedOperations"
                : "automaticPersistedOperations ? .enabled() : .disabled"
            return """
            try self.init(
                singleResponse: \(name),
                endpoint: endpoint,
                method: \(encoder),
                automaticPersistedOperations: \(persistence),
                accept: accept,
                configure: configure
            )
            """
        }

        let accept = entry.isSubscription ? "\"text/event-stream\"" : "accept"
        var body = [
            "self.operation = \(name)",
            "var request = \(types[.urlRequest])(url: endpoint)",
            "request.setValue(\(accept), forHTTPHeaderField: \"Accept\")",
            "try configure(&request)",
        ]
        var arguments = name
        if let retry = plan.retry {
            if entry.isSubscription {
                body.append("self.retry = nil")
            } else {
                switch retry {
                case .method:
                    body.append("self.retry = automaticPersistedOperations.retryMethod(for: method).map { (request, $0) }")
                case .post:
                    body.append("self.retry = automaticPersistedOperations ? (request, \(encoder)) : nil")
                }
                arguments += ", mode: retry == nil ? .document : .hashOnly"
            }
        } else if plan.allowsUnregisteredOperations {
            arguments += ", useRegisteredOperation: useRegisteredOperation"
        }
        body.append("let payload = GraphQLRequestPayload(\(arguments))")
        body.append(usesEncoderHelper ? "try Self.encode(payload, using: \(encoder), into: &request)" : encodePayload)
        body.append("self.urlRequest = request")
        return body.joined(separator: "\n")
    }
}
