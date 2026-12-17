import Foundation

struct GraphQLOperationWriter: SupportOutput {
    let configuration: Configuration
    let hasMutation: Bool
    let hasSubscription: Bool
    let requiresResponseDecodingContext: Bool

    var topLevelTypeNames: [SwiftTypeIdentifier] {
        var typeNames = [
            SwiftTypeIdentifier(swiftName: "GraphQLOperation"),
            SwiftTypeIdentifier(swiftName: "GraphQLSingleResponseOperation"),
            SwiftTypeIdentifier(swiftName: "GraphQLQuery"),
        ]
        if hasMutation {
            typeNames.append(SwiftTypeIdentifier(swiftName: "GraphQLMutation"))
        }
        if hasSubscription {
            typeNames.append(SwiftTypeIdentifier(swiftName: "GraphQLSubscription"))
        }
        return typeNames
    }

    var source: String {
        """
        /// A `GraphQLOperation` represents a GraphQL document containing a single operation.
        \(accessLevel)protocol GraphQLOperation: \(types[.sendable]) {

            /// The optional name of the operation.
            /// https://spec.graphql.org/September2026/#sec-Execution
            static var operationName: \(types[.string])? { get }

            /// The executable string operated on by a GraphQL service, containing
            /// an operation definition and zero or more fragment definitions.
            /// https://spec.graphql.org/September2026/#sec-Document
            static var document: \(types[.string]) { get }\(operationIdentifierRequirement())

            /// The parameterized variables to execute the operation with.
            /// https://spec.graphql.org/September2026/#sec-Language.Variables
            var variables: Variables { get }

            /// The operation's variables erased for request encoding.
            /// Variable-free operations return `nil` so request encoders omit them.
            var requestVariables: AnyEncodable? { get }\(responseDecodingContextRequirement())

            /// Metadata associated with the operation to include in the request.
            var extensions: [\(types[.string]): AnyEncodable]? { get }

            associatedtype Variables: \(types[.encodable]), \(types[.sendable])
            associatedtype Data: \(types[.decodable]), \(types[.sendable])
        }

        extension GraphQLOperation {\(operationIdentifierImplementation())
            \(accessLevel)var requestVariables: AnyEncodable? {
                let requestVariables: AnyEncodable = AnyEncodable(variables)
                return requestVariables
            }\(defaultResponseDecodingContext())
        }

        extension GraphQLOperation where Variables == \(types[.never])? {
            \(accessLevel)var requestVariables: AnyEncodable? { nil }
        }

        /// A `GraphQLSingleResponseOperation` produces one response and can be executed with `URLSession.request`.
        /// Queries and mutations have this capability; subscriptions produce a stream instead.
        \(accessLevel)protocol GraphQLSingleResponseOperation: GraphQLOperation {}

        \(accessLevel)protocol GraphQLQuery: GraphQLSingleResponseOperation {}\(mutationProtocol())\(subscriptionProtocol())
        """
    }

    private func operationIdentifierRequirement() -> String {
        guard configuration.output.support.HTTPSupport?.persistedOperations != nil else { return "" }
        return """


            /// The SHA-256 hash of the UTF-8 bytes of the operation document.
            static var operationIdentifier: \(types[.string]) { get }
        """
    }

    private func operationIdentifierImplementation() -> String {
        guard configuration.output.support.HTTPSupport?.persistedOperations != nil else { return "" }
        return """

            /// Handwritten operations hash on access. Generated operations cache this value in a static let.
            \(accessLevel)static var operationIdentifier: \(types[.string]) {
                computeOperationIdentifier()
            }

            \(accessLevel)static func computeOperationIdentifier() -> \(types[.string]) {
                let digits = \(types[.array])("0123456789abcdef")
                let characters = \(types[.sha256]).hash(data: \(types[.array])(document.utf8)).flatMap { byte in
                    [digits[\(types[.int])(byte >> 4)], digits[\(types[.int])(byte & 0x0f)]]
                }
                return \(types[.string])(characters)
            }

        """
    }

    private func responseDecodingContextRequirement() -> String {
        guard requiresResponseDecodingContext else { return "" }
        return """

            /// Effective directive variables used to decide whether typed fragment spreads are fulfilled.
            var responseDecodingContext: GraphQLResponseDecodingContext { get }
        """
    }

    private func defaultResponseDecodingContext() -> String {
        guard requiresResponseDecodingContext else { return "" }
        return """

            \(accessLevel)var responseDecodingContext: GraphQLResponseDecodingContext {
                GraphQLResponseDecodingContext(directiveVariables: [:])
            }
        """
    }

    private func mutationProtocol() -> String {
        guard hasMutation else { return "" }
        return """


        \(accessLevel)protocol GraphQLMutation: GraphQLSingleResponseOperation {}
        """
    }

    private func subscriptionProtocol() -> String {
        guard hasSubscription else { return "" }
        return """


        \(accessLevel)protocol GraphQLSubscription: GraphQLOperation {}
        """
    }
}
