import Foundation
import Testing

struct ConditionalSelectionTests {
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
        #expect(output.contains("\(response) height: Double\n"))
        #expect(output.contains("\(response) name: String\n"))
        #expect(output.contains("\(fragment) name: String\n"))
        #expect(output.contains("let __typename: String"))
        #expect(output.contains("var name: String {"))
        #expect(!output.contains("var height: Double?"))
        #expect(!output.contains("__set("))
        #expect(!output.contains("WritableKeyPath"))
    }

    @Test
    func retainsDirectiveUsedByNestedSpreadWithUnconditionalSibling() async throws {
        let output = try await CodegenFixture.generate(
            document: """
            query Viewer($show: Boolean!) { viewer { ...Summary ...Details } }
            fragment Summary on Viewer { id ...Details @include(if: $show) }
            fragment Details on Viewer { name }
            """,
            schema: """
            type Query { viewer: Viewer! }
            type Viewer { id: ID!, name: String! }
            """
        )
        #expect(output.contains(#""show": variables.show"#))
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

    @Test
    func insertsTypenameForNamedFragmentSpreadInsideConditionalType() async throws {
        let output = try await CodegenFixture.generate(
            document: """
            fragment CharacterFields on Character { name }

            query Hero {
              hero {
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
    }

    @Test
    func preservesConditionalityForNamedFragmentSpread() async throws {
        let output = try await CodegenFixture.generate(
            document: """
            fragment CharacterFields on Character { name }

            query Hero {
              hero {
                __typename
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

    @Test
    func preservesParentTypenameWhenConditionalFragmentsAppearInMergedObjectSelections() async throws {
        let output = try await CodegenFixture.generate(
            document: """
            fragment ViewerFields on Viewer { name }

            query Hero($includeDetails: Boolean!) {
              hero {
                __typename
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

        #expect(output.components(separatedBy: "let name: String?").count == 2)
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

        #expect(output.components(separatedBy: "let name: String?").count == 2)
        #expect(output.contains(#"__hasViewerFields = fragmentDecodingContext.directiveVariables["includeDetails"] == true"#))
    }

    @Test
    func insertsParentTypenameForConditionalFragmentsInMergedObjectSelections() async throws {
        let output = try await CodegenFixture.generate(
            document: """
            fragment ViewerFields on Viewer { name }

            query Hero($includeDetails: Boolean!) {
              hero {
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
