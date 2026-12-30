import Foundation
import Testing
@testable import GraphQLCodegen

struct ConditionalSelectionTests {
    @Test
    func membershipGrowthIsLinearForNestedSpreads() async throws {
        let depth = 10
        let wrappers = (1...depth).map { "fragment Level\($0) on Query { ...Level\($0 - 1) }" }
        let document = """
        query Test($show: Boolean!) { ...Level\(depth) }
        fragment Conditional on Query { name @include(if: $show) }
        fragment Level0 on Query { name ...Conditional }
        \(wrappers.joined(separator: "\n"))
        """
        let fixture = try CodegenFixture(schema: "type Query { name: String! }", documents: ["Test.graphql": document])
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let configuration = fixture.configuration
        let js = try GraphQLJS()
        let schema = try await SchemaLoader(configuration: configuration, graphQLJS: js, urlSession: .shared).load()
        let resolved = try DocumentsResolver(
            loadedSchema: schema,
            documents: DocumentsLoader(configuration: configuration, graphQLJS: js).load(),
            graphQLJS: js,
            fragmentMode: .masked,
            minifyDocument: false,
        ).resolve()
        let operation = try #require(resolved.operations.first)
        let memberships = operation.resolvedSelectionSet.values.count {
            if case .membership = $0 { return true }
            return false
        }
        // Each wrapper can forward the original field condition and one shared flag.
        #expect(memberships <= 2 * (depth + 1))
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
            """,
        )
        #expect(output.contains("/// Character information.\nenum Details:"))
        #expect(output.contains("/// Display name.\nstruct Identity:"))
    }

    @Test(arguments: [Configuration.Output.Documents.FragmentMode.masked, .unmasked, .mergedOnly])
    func omitsStaticallySkippedSelections(mode: Configuration.Output.Documents.FragmentMode) async throws {
        let output = try await CodegenFixture.generate(
            document: """
            query Viewer($show: Boolean!) {
              id
              ... @include(if: false) { hidden: name }
              ...Details @skip(if: true)
              ...Identity
            }
            fragment Details on Query { name @include(if: $show) }
            fragment Identity on Query { id name @skip(if: true) }
            """,
            schema: "type Query { id: ID! name: String! }",
        ) {
            $0.output.documents.fragmentMode = mode
        }

        #expect(output.contains("let id: ID"))
        #expect(!output.contains("let hidden:"))
        #expect(!output.contains("let name:"))
        #expect(!output.contains("func fragment(_: Details.Key)"))
        #expect(!output.contains("struct Details:"))
        #expect(!output.contains("responseDecodingContext"))
        #expect(output.contains("fragment Details on Query"))
    }

    @Test(arguments: [true, false])
    func masksOnlyNamedFragmentFieldsByDefault(masked: Bool) async throws {
        let output = try await CodegenFixture.generate(
            document: """
            query Hero($show: Boolean!) {
              hero { displayName: name @include(if: $show) ...Details ... on Human { height } }
            }
            fragment Details on Character {
              name
              ... on Human { displayName: name height @include(if: $show) }
            }
            """,
            schema: """
            type Query { hero: Character! }
            interface Character { name: String! }
            type Human implements Character { name: String! height: Float! }
            type Droid implements Character { name: String! }
            """,
        ) {
            if !masked { $0.output.documents.fragmentMode = .unmasked }
        }
        let details = try #require(output.range(of: "enum Details:"))
        let operation = output[..<details.lowerBound]
        #expect(operation.contains("let height: Double\n"))
        #expect(operation.contains("let displayName: String?"))
        #expect(operation.contains("fileprivate let name: String") == masked)
        #expect(operation.contains("var name: String {") == !masked)
        #expect(output[details.upperBound...].contains("let name: String\n"))
    }

    @Test(arguments: [Configuration.Output.Documents.FragmentMode.masked, .unmasked, .mergedOnly])
    func decodingContextFollowsFragmentMode(mode: Configuration.Output.Documents.FragmentMode) async throws {
        let output = try await CodegenFixture.generate(
            document: """
            query Viewer($showID: Boolean!, $showName: Boolean!) { name ...Summary }
            fragment Summary on Query { id @include(if: $showID) ...Details }
            fragment Details on Query { id name @include(if: $showName) }
            """,
            schema: "type Query { id: ID! name: String! }",
        ) {
            $0.output.documents.fragmentMode = mode
        }

        // Only masked Summary needs $showID. Details needs $showName whenever it has a Swift model.
        #expect(output.contains(#""showID": variables.showID"#) == (mode == .masked))
        #expect(output.contains(#""showName": variables.showName"#) == (mode != .mergedOnly))
        guard mode == .mergedOnly else { return }
        #expect(output.contains("let id: ID"))
        #expect(output.contains("let name: String\n"))
        #expect(!output.contains("struct Summary"))
        #expect(!output.contains("struct Details"))
        #expect(!output.contains("func fragment("))
        #expect(!output.contains("responseDecodingContext"))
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
            """,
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
            """,
        )

        #expect(!output.contains("var name:"))
        #expect(output.contains("let name: String"))
        #expect(output.contains("case human(Human)"))
        #expect(output.contains("case other(Other)"))
        #expect(!output.contains("case droid"))
        #expect(!output.contains("func fragment(_: Human.Key)"))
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
            """,
        )

        #expect(output.contains("hero { __typename"))
        #expect(output.contains("func fragment(_: CharacterFields.Key) -> CharacterFields?"))
        #expect(output.contains("func fragment(_: CharacterFields.Key) -> CharacterFields {"))
        #expect(output.contains("return value.fragment(.characterFields)"))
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
            outputRelativePath: "Support/Support.swift",
        )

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
            outputRelativePath: "Support/Support.swift",
        )

        #expect(!output.contains("func subscribe<"))
        #expect(output.contains("var responseDecodingContext: GraphQLResponseDecodingContext { get }"))
        #expect(output.contains("decoder.userInfo[.graphQLResponseDecodingContext] = responseDecodingContext"))
    }

    @Test
    func preservesDecodingContextWithNoAdditionalModelConformances() async throws {
        let output = try await CodegenFixture.generate(
            document: """
            query Viewer($show: Boolean!) { name @include(if: $show) }
            """,
            schema: "type Query { name: String! }",
            outputRelativePath: "Support/Support.swift",
        ) {
            $0.output.support.HTTPSupport = nil
            $0.output.documents.modelConformances = []
        }

        #expect(output.contains("GraphQLResponseDecodingContext"))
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
            outputRelativePath: "Support/Support.swift",
        )

        #expect(!output.contains("graphQLAncestorKeys"))
    }

    @Test
    func includesDirectiveVariablesForFieldsAndFragments() async throws {
        let output = try await CodegenFixture.generate(
            document: """
            fragment ViewerFields on Viewer { name }

            query ConditionalViewer($includeDetails: Boolean!, $includeName: Boolean!) {
              viewer {
                id @include(if: $includeName)
                ...ViewerFields @include(if: $includeDetails)
              }
            }

            query PlainViewer($includeName: Boolean!, $includeNickname: Boolean!) {
              viewer {
                name @include(if: $includeName)
                nickname @include(if: $includeNickname)
              }
            }
            """,
            schema: """
            type Query { viewer: Viewer! }
            type Viewer { id: ID!, name: String!, nickname: String }
            """,
        )

        #expect(output.contains("struct ConditionalViewerQuery: GraphQLQuery"))
        #expect(output.contains("struct PlainViewerQuery: GraphQLQuery"))
        #expect(output.contains("\"includeNickname\": variables.includeNickname"))
        #expect(output.components(separatedBy: "var responseDecodingContext:").count == 3)
        #expect(output.contains("\"includeDetails\": variables.includeDetails"))
        #expect(output.contains("\"includeName\": variables.includeName"))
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
            """,
        )

        #expect(output.contains("func fragment(_: ViewerFields.Key) -> ViewerFields?"))
        #expect(
            output.contains(
                "GraphQLResponseDecodingContext(directiveVariables: [\"includeDetails\": variables.includeDetails])",
            ),
        )
        #expect(output.contains("__selectViewerFields = __directive_includeDetails"))
        #expect(output.contains("self.name = __selectViewerFields ? try container.decode("))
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
            """,
        )

        #expect(output.contains("func fragment(_: ViewerFields.Key) -> ViewerFields?"))
        #expect(output.contains("__selectViewerFields = !__directive_hideDetails"))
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
            """,
        )

        #expect(output.contains("let viewer: Viewer"))
        #expect(output.contains("func fragment(_: ViewerFields.Key) -> ViewerFields?"))
        #expect(output.contains("__selectViewerFields = __directive_includeDetails"))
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
            """,
        )

        #expect(output.contains("hero { __typename"))
        let human = try #require(output.range(of: "struct Human:"))
        let other = try #require(output.range(of: "struct Other:"))
        #expect(output[human.upperBound..<other.lowerBound].contains("let name: String?"))
        #expect(!output[other.upperBound...].contains("let name: String?"))
        #expect(output.contains("__selectViewerFields = __directive_includeDetails"))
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
            """,
        )

        #expect(!output.contains("func fragment(_: ViewerEnvelope.Key) -> ViewerEnvelope?"))
        #expect(output.contains("func fragment(_: ViewerEnvelope.Key) -> ViewerEnvelope {"))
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
            """,
        )

        let human = try #require(output.range(of: "struct Human:"))
        let other = try #require(output.range(of: "struct Other:"))
        #expect(output[human.upperBound..<other.lowerBound].contains("let name: String?"))
        #expect(!output[other.upperBound...].contains("let name: String?"))
        #expect(output.contains("__selectViewerFields = __directive_includeDetails"))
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
            """,
        )

        #expect(!output.contains("var name: String? {"))
        #expect(output.contains("func fragment(_: CharacterFields.Key) -> CharacterFields?"))
        #expect(output.contains("__selectCharacterFields = __directive_includeHuman"))
        #expect(output.contains("__selectCharacterFields = !__directive_hideDroid"))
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
            """,
        )

        #expect(output.contains(#"values["includeDetails"] = switch variables.includeDetails"#))
        #expect(output.contains("case .useDefault: true"))
        #expect(output.contains("case .value(let value): value"))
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
            """,
        )

        #expect(output.contains(#"values["includeDetails"] = switch variables.includeDetails"#))
        #expect(output.contains("case .none: true"))
        #expect(output.contains("case .some(.null): nil"))
        #expect(output.contains("case .some(.value(let value)): value"))
    }
}
