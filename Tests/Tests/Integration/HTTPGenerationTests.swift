import Foundation
import GraphQLCodegen
import Testing

struct HTTPGenerationTests {
    @Test(
        arguments: [false, true],
        [
            Configuration.Output.Support.HTTPSupport.PersistedOperations.automatic,
            .registered(),
            .registered(allowUnregisteredOperations: true),
            nil,
        ]
    )
    func subscriptionRequestOptions(
        enableGETQueries: Bool,
        persistence: Configuration.Output.Support.HTTPSupport.PersistedOperations?
    ) async throws {
        let support = try await CodegenFixture.generate(
            document: "mutation SetVersion { setVersion(version: \"2\") } subscription Ticks { ticks }",
            schema: """
            type Query { version: String! }
            type Mutation { setVersion(version: String!): String! }
            type Subscription { ticks: Int! }
            """,
            outputRelativePath: "Support/Support.swift"
        ) { configuration in
            configuration.output.documents.operations.minifyDocument = false
            configuration.output.support.HTTPSupport = .httpSupport(
                enableGETQueries: enableGETQueries,
                persistedOperations: persistence,
                subscriptionSupport: true
            )
        }

        let start = try #require(support.range(of: "subscription: Operation,"))
        let end = try #require(support[start.upperBound...].range(of: "throws where Operation: GraphQLSubscription"))
        let parameters = support[start.lowerBound..<end.lowerBound]
        #expect(!parameters.contains("automaticPersistedOperations"))
        if enableGETQueries {
            #expect(parameters.contains("strategy: SubscriptionStrategy = .GET()"))
            let strategy = try #require(support.range(of: "enum SubscriptionStrategy"))
            let cases = support[strategy.upperBound...].prefix { $0 != "}" }
            #expect(!cases.contains("AutomaticPersistedOperation"))
        } else {
            #expect(parameters.contains("bodyEncoder: HTTPBodyEncoder"))
        }
        if case .registered(let allowUnregisteredOperations) = persistence {
            #expect(parameters.contains("useRegisteredOperation: Bool = true") == allowUnregisteredOperations)
        }
        #expect(support.contains("Operation.operationIdentifier") == (persistence != nil))
    }
}
