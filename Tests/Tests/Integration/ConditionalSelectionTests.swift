import Foundation
import Testing

struct ConditionalSelectionTests {
    @Test
    func compactsShortNestedFragmentProjections() async throws {
        let output = try await CodegenFixture.generate(
            document: """
            query Profile { viewer { ...Details } }
            fragment Details on User { team { id name } }
            """,
            schema: """
            type Query { viewer: User! }
            type User { team: Team }
            type Team { id: ID! name: String! }
            """
        )
        #expect(output.contains(".init(team: team.map { .init(id: $0.id, name: $0.name) })"))
    }

    @Test
    func preservesDescriptionsOnStructAndEnumFragments() async throws {
        let output = try await CodegenFixture.generate(
            document: """
            query Hero { hero { ...Details } }
            "Character information."
            fragment Details on Character { ...Identity ... on Human { height } }
            "Display name."
            fragment Identity on Character { name }
            """,
            schema: """
            type Query { hero: Character! }
            interface Character { name: String! }
            type Human implements Character { name: String! height: Float! }
            type Droid implements Character { name: String! }
            """
        )
        #expect(output.contains("/// Character information.\nenum Details:"))
        #expect(output.contains("/// Display name.\nstruct Identity:"))
    }

    @Test(arguments: [true, false])
    func mutabilityFollowsTheOwnerOfStoredFields(immutable: Bool) async throws {
        let output = try await CodegenFixture.generate(
            document: """
            query Hero { hero { ...Details ... on Human { height } } }
            fragment Details on Character { name }
            """,
            schema: """
            type Query { hero: Character! }
            interface Character { name: String! }
            type Human implements Character { name: String! height: Float! }
            type Droid implements Character { name: String! }
            """
        ) {
            $0.output.documents.operations.responseData.immutable = immutable
            $0.output.documents.fragments.immutable = !immutable
        }
        let response = immutable ? "let" : "var"
        let fragment = immutable ? "var" : "let"
        let details = try #require(output.range(of: "struct Details:"))
        let operation = output[..<details.lowerBound]
        #expect(operation.contains("\(response) height: Double\n"))
        #expect(operation.contains("\(response) name: String\n"))
        #expect(output[details.upperBound...].contains("\(fragment) name: String\n"))
        #expect(output.contains("let __typename: String"))
        #expect(output.contains("var name: String {"))
        #expect(!output.contains("var height: Double?"))
    }

    @Test
    func commonChildIncludesOnlySelectionsIndependentOfParentType() async throws {
        let output = try await CodegenFixture.generate(
            document: """
            query Hero {
              hero {
                ... on Character { companion { id } }
                ... on Human { companion { name } }
                ... on Droid { companion { name } }
              }
            }
            """,
            schema: """
            type Query { hero: Character! }
            interface Character { companion: Viewer! }
            type Human implements Character { companion: Viewer! }
            type Droid implements Character { companion: Viewer! }
            type Viewer { id: ID! name: String! }
            """
        )

        #expect(output.contains("var companion: Companion {"))
        let human = try #require(output.range(of: "struct Human:"))
        let droid = try #require(output.range(of: "struct Droid:"))
        let other = try #require(output.range(of: "struct Other:"))
        #expect(output[human.upperBound..<droid.lowerBound].contains("let name: String"))
        #expect(output[droid.upperBound..<other.lowerBound].contains("let name: String"))
        let common = output[other.upperBound...]
        #expect(common.contains("let id: ID"))
        #expect(!common.contains("let name:"))
    }

    @Test
    func preservesConditionalityAcrossNestedTypeConditions() async throws {
        let output = try await CodegenFixture.generate(
            document: """
            query Hero {
              hero {
                ... on Human {
                  ... on Character {
                    name
                  }
                }
              }
            }
            """,
            schema: """
            type Query { hero: Character! }
            interface Character { name: String! }
            type Human implements Character { name: String! }
            type Droid implements Character { name: String! }
            """
        )

        #expect(!output.contains("var name:"))
        #expect(output.contains("let name: String"))
        #expect(output.contains("case human(Human)"))
        #expect(output.contains("case other(Other)"))
        #expect(!output.contains("case droid"))
        #expect(!output.contains("__asHuman"))
    }

    @Test(arguments: ["__typename", ""])
    func preservesConditionalityForNamedFragmentSpread(typename: String) async throws {
        let output = try await CodegenFixture.generate(
            document: """
            fragment CharacterFields on Character { name }

            query Hero {
              hero { \(typename)
                ... on Human {
                  ...CharacterFields
                }
              }
            }
            """,
            schema: """
            type Query { hero: Character! }
            interface Character { name: String! }
            type Human implements Character { name: String! }
            type Droid implements Character { name: String! }
            """
        )

        #expect(output.contains("hero { __typename"))
        #expect(output.contains("var __asCharacterFields: CharacterFields?"))
        #expect(output.contains("var __asCharacterFields: CharacterFields {"))
        #expect(output.contains("return value.__asCharacterFields"))
        #expect(!output.contains("responseDecodingContext"))
    }

    @Test
    func generatesDecodingContextSupportForConditionalNamedFragmentSpreads() async throws {
        let output = try await CodegenFixture.generate(
            document: """
            fragment ViewerFields on Viewer { name }

            query Viewer($includeDetails: Boolean!) {
              viewer {
                id
                ...ViewerFields @include(if: $includeDetails)
              }
            }
            """,
            schema: """
            type Query { viewer: Viewer! }
            type Viewer { id: ID!, name: String! }
            """,
            outputRelativePath: "Support/Support.swift"
        )

        #expect(!output.contains("ancestorTypename"))
        #expect(output.contains("struct GraphQLResponseDecodingContext"))
        #expect(output.contains("var responseDecodingContext: GraphQLResponseDecodingContext { get }"))
        #expect(output.contains("decoder.userInfo[.graphQLResponseDecodingContext]"))
    }

    @Test
    func preservesDirectiveContextForHandwrittenQueriesReusingSubscriptionData() async throws {
        let output = try await CodegenFixture.generate(
            document: """
            query Version { version }
            subscription WatchViewer($show: Boolean!) {
              viewer { id ...Details @include(if: $show) }
            }
            fragment Details on Viewer { name }
            """,
            schema: """
            type Query { version: String! }
            type Subscription { viewer: Viewer! }
            type Viewer { id: ID!, name: String! }
            """,
            outputRelativePath: "Support/Support.swift"
        )

        #expect(!output.contains("GraphQLSubscription"))
        #expect(output.contains("var responseDecodingContext: GraphQLResponseDecodingContext { get }"))
        #expect(output.contains("decoder.userInfo[.graphQLResponseDecodingContext] = operation.responseDecodingContext"))
    }

    @Test
    func omitsDecodingContextWhenModelsHaveNoDecoders() async throws {
        let output = try await CodegenFixture.generate(
            document: """
            subscription Hero($show: Boolean!) {
              hero {
                __typename
                companion { id }
                ... on Human { companion { ...Details @include(if: $show) } }
              }
            }
            fragment Details on Viewer { name }
            """,
            schema: """
            type Query { version: String! }
            type Subscription { hero: Character! }
            interface Character { companion: Viewer! }
            type Human implements Character { companion: Viewer! }
            type Droid implements Character { companion: Viewer! }
            type Viewer { id: ID!, name: String! }
            """,
            outputRelativePath: "Support/Support.swift"
        ) {
            $0.output.documents.operations.responseData.conformances = []
            $0.output.documents.fragments.conformances = []
        }

        #expect(!output.contains("GraphQLResponseDecodingContext"))
    }

    @Test
    func omitsAncestorTrackingForConditionsResolvedByResponseCases() async throws {
        let output = try await CodegenFixture.generate(
            document: """
            query Hero {
              hero {
                __typename
                companion { id }
                ... on Human { companion { ...Details } }
              }
            }
            fragment Details on Viewer { name }
            """,
            schema: """
            type Query { hero: Character! }
            interface Character { companion: Viewer! }
            type Human implements Character { companion: Viewer! }
            type Droid implements Character { companion: Viewer! }
            type Viewer { id: ID!, name: String! }
            """,
            outputRelativePath: "Support/Support.swift"
        )

        #expect(!output.contains("GraphQLResponseDecodingContext"))
    }

    @Test
    func addsDecodingContextOnlyToOperationsWithConditionalNamedFragments() async throws {
        let output = try await CodegenFixture.generate(
            document: """
            fragment ViewerFields on Viewer { name }

            query ConditionalViewer($includeDetails: Boolean!, $includeName: Boolean!) {
              viewer {
                id @include(if: $includeName)
                ...ViewerFields @include(if: $includeDetails)
              }
            }

            query PlainViewer($includeName: Boolean!) {
              viewer {
                name @include(if: $includeName)
              }
            }
            """,
            schema: """
            type Query { viewer: Viewer! }
            type Viewer { id: ID!, name: String! }
            """
        )

        #expect(output.contains("struct ConditionalViewerQuery: GraphQLQuery"))
        #expect(output.contains("struct PlainViewerQuery: GraphQLQuery"))
        #expect(output.components(separatedBy: "var responseDecodingContext:").count == 2)
        #expect(output.contains("\"includeDetails\": variables.includeDetails"))
        #expect(!output.contains("\"includeName\": variables.includeName"))
    }

    @Test
    func preservesTypedFragmentSpreadWithIncludeDirective() async throws {
        let output = try await CodegenFixture.generate(
            document: """
            fragment ViewerFields on Viewer { name }

            query Viewer($includeDetails: Boolean!) {
              viewer {
                id
                ...ViewerFields @include(if: $includeDetails)
              }
            }
            """,
            schema: """
            type Query { viewer: Viewer! }
            type Viewer { id: ID!, name: String! }
            """
        )

        #expect(output.contains("var __asViewerFields: ViewerFields?"))
        #expect(
            output.contains(
                "GraphQLResponseDecodingContext(directiveVariables: [\"includeDetails\": variables.includeDetails])"
            )
        )
        #expect(output.contains("""
        __hasViewerFields = fragmentDecodingContext.directiveVariables["includeDetails"] == true
        """))
    }

    @Test
    func preservesTypedFragmentSpreadNestedInConditionalInlineFragment() async throws {
        let output = try await CodegenFixture.generate(
            document: """
            fragment ViewerFields on Viewer { name }

            query Viewer($hideDetails: Boolean!) {
              viewer {
                id
                ... @skip(if: $hideDetails) {
                  ...ViewerFields
                }
              }
            }
            """,
            schema: """
            type Query { viewer: Viewer! }
            type Viewer { id: ID!, name: String! }
            """
        )

        #expect(output.contains("var __asViewerFields: ViewerFields?"))
        #expect(output.contains("""
        __hasViewerFields = fragmentDecodingContext.directiveVariables["hideDetails"] != true
        """))
    }

    @Test
    func preservesFragmentConditionWhenObjectFieldSelectionsAreMerged() async throws {
        let output = try await CodegenFixture.generate(
            document: """
            fragment ViewerFields on Viewer { name }

            query Viewer($includeDetails: Boolean!) {
              viewer { id }
              viewer @include(if: $includeDetails) {
                ...ViewerFields
              }
            }
            """,
            schema: """
            type Query { viewer: Viewer! }
            type Viewer { id: ID!, name: String! }
            """
        )

        #expect(output.contains("let viewer: Viewer"))
        #expect(output.contains("var __asViewerFields: ViewerFields?"))
        #expect(output.contains("""
        __hasViewerFields = fragmentDecodingContext.directiveVariables["includeDetails"] == true
        """))
    }

    @Test(arguments: ["__typename", ""])
    func preservesConditionalFragmentInMergedChild(typename: String) async throws {
        let output = try await CodegenFixture.generate(
            document: """
            fragment ViewerFields on Viewer { name }

            query Hero($includeDetails: Boolean!) {
              hero { \(typename)
                companion { id }
                ... on Human {
                  companion {
                    ...ViewerFields @include(if: $includeDetails)
                  }
                }
              }
            }
            """,
            schema: """
            type Query { hero: Character! }
            interface Character { companion: Viewer! }
            type Human implements Character { companion: Viewer! }
            type Droid implements Character { companion: Viewer! }
            type Viewer { id: ID!, name: String! }
            """
        )

        #expect(output.contains("hero { __typename"))
        let human = try #require(output.range(of: "struct Human:"))
        let other = try #require(output.range(of: "struct Other:"))
        #expect(output[human.upperBound..<other.lowerBound].contains("let name: String?"))
        #expect(!output[other.upperBound...].contains("let name: String?"))
        #expect(output.contains(#"__hasViewerFields = fragmentDecodingContext.directiveVariables["includeDetails"] == true"#))
    }

    @Test
    func preservesParentTypenameThroughTransitiveConditionalNamedFragments() async throws {
        let output = try await CodegenFixture.generate(
            document: """
            fragment ViewerFields on Viewer { name }

            fragment ViewerContainer on Viewer {
              ...ViewerFields @include(if: $includeDetails)
            }

            fragment ViewerEnvelope on Viewer {
              ...ViewerContainer
            }

            query Hero($includeDetails: Boolean!) {
              hero {
                __typename
                companion { id }
                ... on Human {
                  companion {
                    ...ViewerEnvelope
                  }
                }
              }
            }
            """,
            schema: """
            type Query { hero: Character! }
            interface Character { companion: Viewer! }
            type Human implements Character { companion: Viewer! }
            type Droid implements Character { companion: Viewer! }
            type Viewer { id: ID!, name: String! }
            """
        )

        #expect(!output.contains("var __asViewerEnvelope: ViewerEnvelope?"))
        #expect(output.contains("var __asViewerEnvelope: ViewerEnvelope {"))
        #expect(output.contains("\"includeDetails\": variables.includeDetails"))
    }

    @Test
    func resolvesAncestorTypeAndPreservesNestedFragmentDirective() async throws {
        let output = try await CodegenFixture.generate(
            document: """
            fragment ViewerFields on Viewer { name }

            query Hero($includeDetails: Boolean!) {
              hero {
                __typename
                profile { companion { id } }
                ... on Human {
                  profile {
                    companion {
                      ...ViewerFields @include(if: $includeDetails)
                    }
                  }
                }
              }
            }
            """,
            schema: """
            type Query { hero: Character! }
            interface Character { profile: Profile! }
            type Human implements Character { profile: Profile! }
            type Droid implements Character { profile: Profile! }
            type Profile { companion: Viewer! }
            type Viewer { id: ID!, name: String! }
            """
        )

        let human = try #require(output.range(of: "struct Human:"))
        let other = try #require(output.range(of: "struct Other:"))
        #expect(output[human.upperBound..<other.lowerBound].contains("let name: String?"))
        #expect(!output[other.upperBound...].contains("let name: String?"))
        #expect(output.contains(#"__hasViewerFields = fragmentDecodingContext.directiveVariables["includeDetails"] == true"#))
    }

    @Test
    func mergesTypedFragmentConditionsAcrossConcreteTypes() async throws {
        let output = try await CodegenFixture.generate(
            document: """
            fragment CharacterFields on Character { name }

            query Hero($includeHuman: Boolean!, $hideDroid: Boolean!) {
              hero {
                __typename
                ... on Human {
                  ...CharacterFields @include(if: $includeHuman)
                }
                ... on Droid {
                  ...CharacterFields @skip(if: $hideDroid)
                }
              }
            }
            """,
            schema: """
            type Query { hero: Character! }
            interface Character { name: String! }
            type Human implements Character { name: String! }
            type Droid implements Character { name: String! }
            """
        )

        #expect(!output.contains("var name: String? {"))
        #expect(output.contains("var __asCharacterFields: CharacterFields?"))
        #expect(output.contains(#"__hasCharacterFields = fragmentDecodingContext.directiveVariables["includeHuman"] == true"#))
        #expect(output.contains(#"__hasCharacterFields = fragmentDecodingContext.directiveVariables["hideDroid"] != true"#))
    }

    @Test
    func includesDefaultedBooleanDirectiveVariablesInResponseDecodingContext() async throws {
        let output = try await CodegenFixture.generate(
            document: """
            fragment ViewerFields on Viewer { name }

            query Viewer($includeDetails: Boolean! = true) {
              viewer {
                id
                ...ViewerFields @include(if: $includeDetails)
              }
            }
            """,
            schema: """
            type Query { viewer: Viewer! }
            type Viewer { id: ID!, name: String! }
            """
        )

        #expect(output.contains("case .useDefault: directiveVariables[\"includeDetails\"] = true"))
        #expect(output.contains("case .value(let value): directiveVariables[\"includeDetails\"] = value"))
    }

    @Test
    func includesDefaultedNullableBooleanDirectiveVariablesInResponseDecodingContext() async throws {
        let output = try await CodegenFixture.generate(
            document: """
            fragment ViewerFields on Viewer { name }

            query Viewer($includeDetails: Boolean = true) {
              viewer {
                id
                ...ViewerFields @include(if: $includeDetails)
              }
            }
            """,
            schema: """
            type Query { viewer: Viewer! }
            type Viewer { id: ID!, name: String! }
            """
        )

        #expect(output.contains("case .none: directiveVariables[\"includeDetails\"] = true"))
        #expect(output.contains("case .some(.null): break"))
        #expect(output.contains("case .some(.value(let value)): directiveVariables[\"includeDetails\"] = value"))
    }
}
