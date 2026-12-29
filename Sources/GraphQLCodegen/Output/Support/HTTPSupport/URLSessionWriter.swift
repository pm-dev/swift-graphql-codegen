import Foundation

struct URLSessionWriter: SupportOutput {
    let plan: HTTPGenerationPlan
    let configuration: Configuration
    let topLevelTypeNames: [SwiftTypeIdentifier] = []

    var source: String {
        """
        /// Defaults conform to https://graphql.github.io/graphql-over-http/draft/
        extension \(types[.urlSession]) {
            \(accessLevel)enum HTTPError: \(types[.error]) {
                case invalidType(\(types[.urlResponse]))
        \(responseErrors)
            }\(singleResponse)
        }
        """
    }

    private var responseErrors: String {
        var cases: [String] = []
        if plan.includesSingleResponses {
            cases.append("case invalidContentType(\(types[.string])?)")
            cases.append("case badResponse(\(types[.httpURLResponse]), \(types[.data]))")
        }
        if plan.includesSubscriptions {
            cases.append("case badSubscriptionResponse(\(types[.httpURLResponse]))")
        }
        return cases.joined(separator: "\n").indented(by: 2)
    }

    private var singleResponse: String {
        guard plan.includesSingleResponses else { return "" }
        return """

            /// Executes a single-response GraphQL operation.
            /// - Parameters:
            ///   - request: The request containing the `URLRequest` to be performed.
            ///   - decoder: Decodes the full GraphQL response. Custom decoders must supply the
            ///     operation’s decoding context when its selections depend on directive variables.
            \(accessLevel)func request<Operation: GraphQLSingleResponseOperation>(
                _ request: GraphQLRequest<Operation>,
                decoder: (Operation, \(types[.data])) throws -> GraphQLResponse<Operation.Data> = GraphQLRequest<Operation>.defaultDecoder
            ) async throws -> GraphQLResponse<Operation.Data>.ExecutionResult {
        \(execution)
                switch result {
                case .executionResult(let executionResult): return executionResult
                case .requestError(let error): throw error
                }
            }
        """
    }

    private var execution: String {
        guard plan.retry != nil else {
            return """
            \(attempt.indented(by: 2))
                    let result = try decoder(request.operation, data)
            """
        }
        return """
                func execute(_ urlRequest: \(types[.urlRequest])) async throws -> GraphQLResponse<Operation.Data> {
        \(attempt.indented(by: 3))
                    return try decoder(request.operation, data)
                }

                var result = try await execute(request.urlRequest)
                if case .requestError(let error) = result,
                   error.errors.contains(where: { error in
                       if case .string("PERSISTED_QUERY_NOT_FOUND")? = error.extensions?["code"] {
                           return true
                       }
                       return error.message == "PersistedQueryNotFound"
                   }),
                   let retry = try request.persistedOperationRetry() {
                    result = try await execute(retry)
                }
        """
    }

    private var attempt: String {
        """
        let (data, response) = try await data(for: \(plan.retry != nil ? "urlRequest" : "request.urlRequest"))
        guard let httpResponse = response as? \(types[.httpURLResponse]) else {
            throw HTTPError.invalidType(response)
        }
        let contentType = httpResponse.value(forHTTPHeaderField: \"content-type\")
        let mediaType = contentType?.split(separator: \";\", maxSplits: 1).first.map {
            $0.trimmingCharacters(in: .whitespaces)
        }
        let isGraphQLResponse = mediaType?.caseInsensitiveCompare(
            \"application/graphql-response+json\"
        ) == .orderedSame
        let isJSONResponse = mediaType?.caseInsensitiveCompare(\"application/json\") == .orderedSame
        guard isGraphQLResponse || isJSONResponse else {
            throw HTTPError.invalidContentType(contentType)
        }
        guard isGraphQLResponse || (200..<300).contains(httpResponse.statusCode) else {
            throw HTTPError.badResponse(httpResponse, data)
        }
        """
    }
}
