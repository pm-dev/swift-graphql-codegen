import Foundation

struct GraphQLOperationWriter: SupportOutput {
    let configuration: Configuration
    let plan: HTTPGenerationPlan

    var topLevelTypeNames: [SwiftTypeIdentifier] {
        (["GraphQLOperation"] + protocols.map(\.name)).map { SwiftTypeIdentifier(swiftName: $0) }
    }

    var source: String {
        let declarations = protocols.map { "\(accessLevel)protocol \($0.name): \($0.parent) {}" }
        return """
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

        \(declarations.joined(separator: "\n\n"))
        """
    }

    private var protocols: [(name: String, parent: String)] {
        var result: [(String, String)] = []
        let shared = plan.kinds.contains(.query) && plan.kinds.contains(.mutation)
        let parent = shared ? plan.singleResponseProtocol : "GraphQLOperation"
        if shared { result.append((parent, "GraphQLOperation")) }
        if plan.kinds.contains(.query) { result.append(("GraphQLQuery", parent)) }
        if plan.kinds.contains(.mutation) { result.append(("GraphQLMutation", parent)) }
        if plan.includesSubscriptions { result.append(("GraphQLSubscription", "GraphQLOperation")) }
        return result
    }

    private func operationIdentifierRequirement() -> String {
        guard plan.persistence != nil else { return "" }
        return """


            /// The SHA-256 hash of the UTF-8 bytes of the operation document.
            static var operationIdentifier: \(types[.string]) { get }
        """
    }

    private func operationIdentifierImplementation() -> String {
        guard plan.persistence != nil else { return "" }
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
        guard plan.requiresResponseDecodingContext else { return "" }
        return """

            /// Effective directive variables used to decide whether typed fragment spreads are fulfilled.
            var responseDecodingContext: GraphQLResponseDecodingContext { get }
        """
    }

    private func defaultResponseDecodingContext() -> String {
        guard plan.requiresResponseDecodingContext else { return "" }
        return """

            \(accessLevel)var responseDecodingContext: GraphQLResponseDecodingContext {
                GraphQLResponseDecodingContext(directiveVariables: [:])
            }
        """
    }
}
