struct GraphQLResponseWriter: SupportOutput {
    let configuration: Configuration
    let decodingRequirements: ResolvedDocuments.DecodingRequirements

    var topLevelTypeNames: [SwiftTypeIdentifier] {
        var typeNames = [SwiftTypeIdentifier(swiftName: "GraphQLResponse")]
        if decodingRequirements.directiveVariables || decodingRequirements.ancestorTypenames {
            typeNames.append(SwiftTypeIdentifier(swiftName: "GraphQLResponseDecodingContext"))
        }
        return typeNames
    }

    var source: String {
        directiveContext() + ancestorTypenames() + """
        \(accessLevel)enum GraphQLResponse<Data>: \(types[.decodable]), \(types[.sendable]) where Data: \(types[.decodable]), Data: \(types[.sendable]) {
            \(accessLevel)struct ExecutionResult: \(types[.sendable]) {
                \(accessLevel)enum Outcome: \(types[.sendable]) {
                    case success(Data)
                    case partial(Data, errors: [GraphQLError])
                    case failure(errors: [GraphQLError])
                }

                \(accessLevel)let outcome: Outcome
                \(accessLevel)let extensions: [\(types[.string]): JSONValue]?

                \(accessLevel)var data: Data? {
                    switch outcome {
                    case .success(let data), .partial(let data, _): data
                    case .failure: nil
                    }
                }

                \(accessLevel)var errors: [GraphQLError]? {
                    switch outcome {
                    case .success: nil
                    case .partial(_, let errors), .failure(let errors): errors
                    }
                }
            }

            \(accessLevel)struct RequestError: \(types[.error]), \(types[.sendable]) {
                \(accessLevel)let errors: [GraphQLError]
                \(accessLevel)let extensions: [\(types[.string]): JSONValue]?
            }

            case executionResult(ExecutionResult)
            case requestError(RequestError)

            private enum CodingKeys: \(types[.string]), \(types[.codingKey]) {
                case data
                case errors
                case extensions
            }

            \(accessLevel)init(from decoder: \(types[.decoder])) throws {
                let container = try decoder.container(keyedBy: CodingKeys.self)
                let errors = try container.decodeIfPresent([GraphQLError].self, forKey: .errors) ?? []
                let extensions = try container.decodeIfPresent([\(types[.string]): JSONValue].self, forKey: .extensions)
                let outcome: ExecutionResult.Outcome
                if let data = try container.decodeIfPresent(Data.self, forKey: .data) {
                    outcome = errors.isEmpty ? .success(data) : .partial(data, errors: errors)
                } else {
                    guard !errors.isEmpty else {
                        throw \(types[.decodingError]).dataCorruptedError(
                            forKey: .errors,
                            in: container,
                            debugDescription: "A response with null or missing data requires a non-empty list of errors."
                        )
                    }
                    guard container.contains(.data) else {
                        self = .requestError(RequestError(errors: errors, extensions: extensions))
                        return
                    }
                    outcome = .failure(errors: errors)
                }
                self = .executionResult(ExecutionResult(outcome: outcome, extensions: extensions))
            }
        }
        """
    }

    private func directiveContext() -> String {
        guard decodingRequirements.directiveVariables else { return "" }
        return """
        /// Carries the effective Boolean operation variables needed to decode conditional selections.
        \(accessLevel)struct GraphQLResponseDecodingContext: \(types[.sendable]) {
            \(accessLevel)let directiveVariables: [\(types[.string]): \(types[.bool])]

            /// Creates a context from effective directive values, including applied operation defaults.
            \(accessLevel)init(directiveVariables: [\(types[.string]): \(types[.bool])]) {
                self.directiveVariables = directiveVariables
            }
        }

        extension \(types[.codingUserInfoKey]) {
            /// Makes the operation's directive variables available throughout nested response decoding.
            \(accessLevel)static let graphQLResponseDecodingContext = \(types[.codingUserInfoKey])(
                rawValue: "GraphQLResponseDecodingContext"
            )!
        }

        extension \(types[.decoder]) {
            /// Reads an effective Boolean variable required by an @include or @skip directive.
            \(accessLevel)func graphQLDirectiveVariable(_ name: \(types[.string])) throws -> \(types[.bool]) {
                guard let context = userInfo[.graphQLResponseDecodingContext] as? GraphQLResponseDecodingContext,
                      let value = context.directiveVariables[name] else {
                    throw \(types[.decodingError]).dataCorrupted(.init(
                        codingPath: codingPath,
                        debugDescription: "Missing GraphQL directive variable $\\(name)."
                    ))
                }
                return value
            }
        }


        """
    }

    private func ancestorTypenames() -> String {
        guard decodingRequirements.ancestorTypenames else { return "" }
        let declaration = decodingRequirements.directiveVariables ? "extension" : "\(accessLevel)enum"
        return """
        \(declaration) GraphQLResponseDecodingContext {
            private typealias Ancestor = (typename: \(types[.string])?, keys: [\(types[.string])])
            private static let ancestors = \(types[.taskLocal])<[Ancestor]>(wrappedValue: [])

            \(accessLevel)static func withAncestorTypename<Value>(
                _ typename: \(types[.string])?,
                keys: [\(types[.string])] = [],
                _ decode: () throws -> Value
            ) rethrows -> Value {
                try ancestors.withValue(ancestors.get() + [(typename, keys)], operation: decode)
            }

            private static func ancestor(levelsUp: \(types[.int])) -> Ancestor? {
                let stack = ancestors.get()
                let index = stack.count - levelsUp
                return stack.indices.contains(index) ? stack[index] : nil
            }

            \(accessLevel)static func ancestorTypename(levelsUp: \(types[.int])) -> \(types[.string])? {
                ancestor(levelsUp: levelsUp)?.typename
            }

            \(accessLevel)static func ancestorContains(_ key: \(types[.string]), levelsUp: \(types[.int])) -> \(types[.bool]) {
                ancestor(levelsUp: levelsUp)?.keys.contains(key) == true
            }
        }


        """
    }
}
