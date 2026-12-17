import Foundation
import GraphQLCodegen
import Testing

struct GraphQLCodeGeneratorTests {
    private static let testsDirectory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent() // Inside 'Integration'
        .deletingLastPathComponent() // Inside 'Tests'
        .deletingLastPathComponent() // Inside root 'Tests'

    private let definitionsDirectory = GraphQLCodeGeneratorTests.testsDirectory
        .appending(path: "Fixtures/Definitions/Integration", directoryHint: .isDirectory)
    private let expectedDirectory = GraphQLCodeGeneratorTests.testsDirectory
        .appending(path: "Fixtures/Generated", directoryHint: .isDirectory)

    @Test
    func preservesExecutableDescriptionsAsDocumentation() async throws {
        let output = try await runCodegen(
            document: #"""
            """
            Loads the **viewer**.

            Use this operation for profile screens.
            """
            query Viewer(
              "Include the viewer's `name`."
              $includeName: Boolean!
            ) {
              viewer {
                ...ViewerFields
              }
            }

            "Shared viewer fields."
            fragment ViewerFields on Viewer {
              name @include(if: $includeName)
            }
            """#,
            schema: """
            type Query { viewer: Viewer! }
            type Viewer { name: String! }
            """
        )

        #expect(
            output.contains(
                "/// Loads the **viewer**.\n" +
                    "/// \n" +
                    "/// Use this operation for profile screens.\n" +
                    "struct ViewerQuery"
            )
        )
        #expect(
            output.contains(
                "    /// - Parameters:\n" +
                    "    ///   - includeName: Include the viewer's `name`.\n" +
                    "    init("
            )
        )
        #expect(
            output.contains(
                "        /// Include the viewer's `name`.\n" +
                    "        let includeName: Bool"
            )
        )
        #expect(output.contains("""
        /// Shared viewer fields.
        struct ViewerFields
        """))
        #expect(
            output.contains(
                "static let document = #\"\"\"\n" +
                    "    query Viewer($includeName:Boolean!){viewer{...ViewerFields}}" +
                    "fragment ViewerFields on Viewer{name@include(if:$includeName)}"
            )
        )
        #expect(!output.contains("minifiedDocument"))
    }

    @Test
    func preservesDocumentFormattingWhenMinificationIsDisabled() async throws {
        let output = try await runCodegen(
            document: """
            query Viewer {
              viewer {
                id
                name
              }
            }
            """,
            schema: """
            type Query { viewer: Viewer! }
            type Viewer { id: ID!, name: String! }
            """
        ) {
            $0.output.documents.operations.minifyDocument = false
        }

        #expect(
            output.contains(
                ##"""
                static let document = #"""
                    query Viewer {
                      viewer {
                        id
                        name
                      }
                    }
                    """#
                """##
            )
        )
        #expect(!output.contains("query Viewer{viewer{id name}}"))
    }

    @Test
    func rendersNestedDefaultsWithoutOpeningSwiftComments() async throws {
        let output = try await runCodegen(
            document: #"query Viewer($input: Input = {values: ["a\"b\n/*/"]}) { value(input: $input) }"#,
            schema: "input Input { values: [String] } type Query { value(input: Input): Int }"
        )
        #expect(output.contains(#"/* {values: ["a\"b\n/ * /"]} */"#))
    }

    @Test
    func preservesSignificantBytesInUnminifiedDocuments() async throws {
        let schema = "type Query { value: Int! }"
        let crlf = try await runCodegen(document: "query Value {\r\n  value\r\n}", schema: schema) {
            $0.output.documents.operations.minifyDocument = false
        }
        #expect(crlf.contains(#"static let document = "query Value {\r\n  value\r\n}""#))

        let whitespace = try await runCodegen(document: "query Value {\n  \n  value\n}", schema: schema) {
            $0.output.documents.operations.minifyDocument = false
        }
        #expect(whitespace.contains("    query Value {\n      \n      value\n    }"))
    }

    @Test
    func generatesCodeForValidSchemaAndDocument() async throws {
        let generatedDirectory = FileManager.default.temporaryDirectory.appending(
            path: UUID().uuidString,
            directoryHint: .isDirectory
        )
        try FileManager.default.createDirectory(at: generatedDirectory, withIntermediateDirectories: true)
        defer {
            // Best-effort test cleanup; retaining a temporary directory does not affect test behavior.
            try? FileManager.default.removeItem(at: generatedDirectory)
        }
        let operationsDirectory = generatedDirectory.appending(path: "Operations", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: operationsDirectory, withIntermediateDirectories: true)
        for operationFile in [
            "NodeQuery.graphql",
            "SetStateMutation.graphql",
            "StateChangedSubscription.graphql",
        ] {
            try FileManager.default.copyItem(
                at: definitionsDirectory.appending(
                    path: "Operations/\(operationFile)",
                    directoryHint: .notDirectory
                ),
                to: operationsDirectory.appending(path: operationFile, directoryHint: .notDirectory)
            )
        }
        try await Codegen(
            .configuration(
                input: .input(
                    schemaSource: .SDLSchemaFile(
                        definitionsDirectory.appending(
                            path: "schema.sdl",
                            directoryHint: .notDirectory
                        )
                    ),
                    documentDirectories: [operationsDirectory]
                ),
                output: .output(
                    schema: .schema(
                        directory: generatedDirectory.appending(path: "SchemaTypes", directoryHint: .isDirectory),
                        enums: .enums(
                            conformances: ["Encodable", "Sendable", "CaseIterable"],
                            caseConversion: .conversion(from: .macro, to: .lowerCamel)
                        )
                    ),
                    documents: .documents(
                        directory: .directory(
                            operationsDirectory
                        )
                    ),
                    support: .support(
                        directory: generatedDirectory.appending(path: "Support", directoryHint: .isDirectory),
                        HTTPSupport: .httpSupport(
                            enableGETQueries: true,
                            subscriptionSupport: true
                        )
                    )
                )
            )
        ).run()
        try OutputFile.allCases.forEach { outputFile in
            try verifyOutputFile(outputFile, generatedDirectory: generatedDirectory)
        }
    }

    @Test
    func usesCaseLevelIndirectionForRecursiveInputObjects() async throws {
        let output = try await runCodegen(
            document: """
            query Viewer($input: RecursiveInput) {
              value(input: $input)
            }
            """,
            schema: """
            input RecursiveInput {
              nested: RecursiveInput
            }
            type Query { value(input: RecursiveInput): String! }
            """,
            outputRelativePath: "Support/Support.swift"
        )

        #expect(!output.contains("indirect enum GraphQLNullable"))
        #expect(output.contains("indirect case value(T)"))
    }

    @Test
    func groupsFieldDeprecationsInSelectionOrder() async throws {
        let output = try await runCodegen(
            document: """
            query Viewer {
              hero {
                ... on Jedi { name legacy }
                ... on Human { name legacy }
                ... on Droid { name legacy }
              }
            }
            """,
            schema: """
            type Query { hero: Character! }
            union Character = Human | Droid | Jedi
            type Human { name: String! @deprecated legacy: String! @deprecated(reason: "Use id") }
            type Jedi { name: String! legacy: String! @deprecated(reason: "Use model") }
            type Droid { name: String! legacy: String! @deprecated(reason: "Use model") }
            """
        )

        #expect(output.contains("let name: String"))
        #expect(output.contains(#"message: "Jedi.legacy, Droid.legacy: Use model. Human.legacy: Use id""#))
        #expect(output.components(separatedBy: "@available(*, deprecated").count == 2)
    }

    @Test
    func preservesConditionalityAcrossNestedTypeConditions() async throws {
        let output = try await runCodegen(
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

        #expect(output.contains("let name: String?"))
    }

    @Test(arguments: [
        "info: __schema { queryType { name } }",
        #"__type(name: "Query") { name }"#,
    ])
    func diagnosesSchemaIntrospectionInClientOperations(selection: String) async {
        await expectCodegenError(containing: "unsupported in generated client operations") {
            try await runCodegen(document: "query Viewer { \(selection) }", schema: "type Query { value: String }")
        }
    }

    @Test
    func rejectsAliasesImpersonatingTypename() async {
        await expectCodegenError(containing: "reserved for the __typename field") {
            try await runCodegen(document: "query Viewer { __typename: name }", schema: "type Query { name: String! }")
        }
    }

    @Test
    func generatesFragmentTypeOnlyWhenAResponseReferencesIt() async throws {
        let schema = """
        interface Named { name: String! }
        type User implements Named { name: String! }
        type Post { title: String! }
        union Result = User | Post
        type Query { result: Result! user: User! }
        """
        let document = """
        fragment Label on Named { name }
        query Search { result { __typename ...Label } }
        """

        let inlined = try await runCodegen(document: document, schema: schema)
        #expect(inlined.contains("let name: String?"))
        #expect(!inlined.contains("struct Label"))

        let shared = try await runCodegen(
            document: document + "\nquery Viewer { user { ...Label } }",
            schema: schema
        )
        #expect(shared.contains("struct Label:"))
        #expect(shared.contains("let __Label: Label"))
    }

    @Test
    func requiresTypenameForNamedFragmentSpreadInsideConditionalType() async {
        await expectCodegenError(containing: "'__typename' needed in selection set under the 'hero' field") {
            try await runCodegen(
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
        }
    }

    @Test
    func preservesConditionalityForNamedFragmentSpread() async throws {
        let output = try await runCodegen(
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

        #expect(output.contains("let __CharacterFields: CharacterFields?"))
        #expect(
            output.contains(
                "__CharacterFields = __typename == \"Human\" ? try CharacterFields(from: decoder) : nil"
            )
        )
        #expect(!output.contains("responseDecodingContext"))
    }

    @Test
    func generatesDecodingContextSupportForConditionalNamedFragmentSpreads() async throws {
        let output = try await runCodegen(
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

        #expect(output.contains("struct GraphQLResponseDecodingContext"))
        #expect(output.contains("var responseDecodingContext: GraphQLResponseDecodingContext { get }"))
        #expect(output.contains("decoder.userInfo[.graphQLResponseDecodingContext]"))
    }

    @Test
    func addsDecodingContextOnlyToOperationsWithConditionalNamedFragments() async throws {
        let output = try await runCodegen(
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
        let output = try await runCodegen(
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

        #expect(output.contains("let __ViewerFields: ViewerFields?"))
        #expect(
            output.contains(
                "GraphQLResponseDecodingContext(directiveVariables: [\"includeDetails\": variables.includeDetails])"
            )
        )
        #expect(output.contains("""
        __ViewerFields = fragmentDecodingContext.directiveVariables["includeDetails"] == true \
        ? try ViewerFields(from: decoder) : nil
        """))
    }

    @Test
    func preservesTypedFragmentSpreadNestedInConditionalInlineFragment() async throws {
        let output = try await runCodegen(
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

        #expect(output.contains("let __ViewerFields: ViewerFields?"))
        #expect(output.contains("""
        __ViewerFields = fragmentDecodingContext.directiveVariables["hideDetails"] != true \
        ? try ViewerFields(from: decoder) : nil
        """))
    }

    @Test
    func preservesFragmentConditionWhenObjectFieldSelectionsAreMerged() async throws {
        let output = try await runCodegen(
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
        #expect(output.contains("let __ViewerFields: ViewerFields?"))
        #expect(output.contains("""
        __ViewerFields = fragmentDecodingContext.directiveVariables["includeDetails"] == true \
        ? try ViewerFields(from: decoder) : nil
        """))
    }

    @Test
    func preservesParentTypenameWhenConditionalFragmentsAppearInMergedObjectSelections() async throws {
        let output = try await runCodegen(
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

        #expect(output.contains("""
        companion = try GraphQLResponseDecodingContext.withAncestorTypename(__typename) { \
        try container.decode(Companion.self, forKey: .companion) }
        """))
        #expect(output.contains("""
        (GraphQLResponseDecodingContext.ancestorTypename(levelsUp: 1) == "Human" && \
        fragmentDecodingContext.directiveVariables["includeDetails"] == true)
        """))
    }

    @Test
    func preservesParentTypenameThroughTransitiveConditionalNamedFragments() async throws {
        let output = try await runCodegen(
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

        #expect(output.contains("let __ViewerEnvelope: ViewerEnvelope?"))
        #expect(output.contains("""
        companion = try GraphQLResponseDecodingContext.withAncestorTypename(__typename) { \
        try container.decode(Companion.self, forKey: .companion) }
        """))
        #expect(output.contains("""
        __ViewerEnvelope = GraphQLResponseDecodingContext.ancestorTypename(levelsUp: 1) == "Human" \
        ? try ViewerEnvelope(from: decoder) : nil
        """))
        #expect(output.contains("\"includeDetails\": variables.includeDetails"))
    }

    @Test
    func preservesAncestorTypenameAcrossMultipleNestedObjectSelections() async throws {
        let output = try await runCodegen(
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

        #expect(output.contains("GraphQLResponseDecodingContext.withAncestorTypename(__typename)"))
        #expect(output.contains("GraphQLResponseDecodingContext.withAncestorTypename(nil)"))
        #expect(output.contains("GraphQLResponseDecodingContext.ancestorTypename(levelsUp: 2) == \"Human\""))
    }

    @Test
    func requiresParentTypenameForConditionalFragmentsInMergedObjectSelections() async {
        await expectCodegenError(containing: "'__typename' needed in selection set under the 'hero' field") {
            try await runCodegen(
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
        }
    }

    @Test
    func mergesTypedFragmentConditionsAcrossConcreteTypes() async throws {
        let output = try await runCodegen(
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

        #expect(output.contains("let __CharacterFields: CharacterFields?"))
        #expect(output.contains("""
        ((__typename == "Human" && fragmentDecodingContext.directiveVariables["includeHuman"] == true) || \
        (__typename == "Droid" && fragmentDecodingContext.directiveVariables["hideDroid"] != true))
        """))
    }

    @Test
    func includesDefaultedBooleanDirectiveVariablesInResponseDecodingContext() async throws {
        let output = try await runCodegen(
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
        let output = try await runCodegen(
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

    @Test
    func rejectsCollidingFragmentProperties() async {
        await expectCodegenError(containing: "Swift property '__details'") {
            try await runCodegen(
                document: "query Viewer { __details: value ...details } fragment details on Query { value }",
                schema: "type Query { value: Int }"
            )
        }
        await expectCodegenError(containing: "Swift property '__typenameFragment'") {
            try await runCodegen(
                document: """
                query Viewer { ...typename ...typenameFragment }
                fragment typename on Query { first: __typename }
                fragment typenameFragment on Query { second: __typename }
                """,
                schema: "type Query { value: Int }"
            )
        }
    }

    @Test
    func acceptsFragmentNamedTypenameAlongsideTypenameField() async throws {
        let output = try await runCodegen(
            document: """
            fragment typename on Character { name }

            query Hero {
              hero {
                __typename
                ... on Human {
                  ...typename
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

        #expect(output.contains("let __typename: String"))
        #expect(output.contains("let __typenameFragment: Typename?"))
        #expect(
            output.contains(
                "__typenameFragment = __typename == \"Human\" ? try Typename(from: decoder) : nil"
            )
        )
    }

    @Test
    func rejectsAliasesThatProduceConflictingNestedTypeNames() async {
        await expectCodegenError(containing: "conflicting Swift nested type names") {
            try await runCodegen(
                document: """
                query Viewer {
                  viewer: viewer(id: "1") { name }
                  Viewer: viewer(id: "2") { name }
                }
                """,
                schema: """
                type Query { viewer(id: ID!): Viewer! }
                type Viewer { name: String! }
                """
            )
        }
    }

    @Test
    func reportsValidationErrorsForMultipleOperations() async {
        await expectCodegenError(
            containing: [
                "Operation: First",
                "Cannot query field \"first\"",
                "Operation: Second",
                "Cannot query field \"second\"",
            ]
        ) {
            try await runCodegen(
                document: """
                query First { first }
                query Second { second }
                """,
                schema: """
                type Query { value: String! }
                """
            )
        }
    }

    @Test
    func rejectsFieldAndFragmentThatProduceConflictingTypeNames() async {
        await expectCodegenError(containing: "response key and fragment name") {
            try await runCodegen(
                document: """
                query Viewer {
                  foo: viewer { name }
                  ...foo
                }
                fragment foo on Query { version }
                """,
                schema: """
                type Query {
                  viewer: Viewer!
                  version: String!
                }
                type Viewer { name: String! }
                """
            )
        }
    }

    @Test
    func rejectsResponseKeyThatConflictsWithCodingKeys() async {
        await expectCodegenError(containing: "conflicts with a generated Swift type name") {
            try await runCodegen(
                document: """
                query Viewer {
                  codingKeys: viewer { name }
                }
                """,
                schema: """
                type Query { viewer: Viewer! }
                type Viewer { name: String! }
                """
            )
        }
    }

    @Test
    func qualifiesOnlyShadowedTypesInResponseModels() async throws {
        let output = try await runCodegen(
            document: """
            query Viewer {
              codingKey
              decoder: viewer { id ...Details }
            }
            fragment Details on Viewer { name }
            """,
            schema: """
            scalar CodingKey
            type Query { codingKey: CodingKey! viewer: Viewer! }
            type Viewer { id: ID! name: String! }
            """
        )

        #expect(output.contains("let codingKey: CodingKey"))
        #expect(output.contains("enum CodingKeys: Swift.CodingKey"))
        #expect(output.contains("init(from decoder: Swift.Decoder)"))
        #expect(!output.contains("Swift.String"))
        #expect(!output.contains("Swift.Decodable"))
    }

    @Test
    func qualifiesShadowedInt() async throws {
        let output = try await runCodegen(
            document: "query Viewer { int: viewer { count } count }",
            schema: "type Query { viewer: Query! count: Int! }"
        )
        #expect(output.contains("let count: Swift.Int"))

        let topLevel = try await runCodegen(
            document: "query Viewer { ...Int } fragment Int on Query { count }",
            schema: "type Query { count: Int! }"
        )
        #expect(topLevel.contains("count: Swift.Int"))
    }

    @Test
    func qualifiesDefaultScalarTypeShadowedByFragment() async throws {
        let output = try await runCodegen(
            document: "query Viewer { ...String } fragment String on Query { label }",
            schema: "scalar Label type Query { label: Label! }",
            outputRelativePath: "SchemaTypes/Schema.swift"
        )
        #expect(output.contains("typealias Label = Swift.String"))
    }

    @Test(arguments: ["String", "Int", "Int32", "Bool", "Double", "Error"])
    func preservesScalarMappingsToFragments(_ typeName: String) async throws {
        let output = try await runCodegen(
            document: "query Viewer { payload ...\(typeName) } fragment \(typeName) on Query { message }",
            schema: "scalar Payload type Query { payload: Payload! message: String! }",
            outputRelativePath: "SchemaTypes/Schema.swift"
        ) {
            $0.output.schema.scalars.scalarMapping["Payload"] = .scalar(typeName: typeName)
        }
        #expect(output.contains("typealias Payload = \(typeName)"))
    }

    @Test
    func preservesExplicitlyQualifiedScalarMapping() async throws {
        let output = try await runCodegen(
            document: "query Viewer { ...Double } fragment Double on Query { amount }",
            schema: "scalar Amount type Query { amount: Amount! }",
            outputRelativePath: "SchemaTypes/Schema.swift"
        ) {
            $0.output.schema.scalars.scalarMapping["Amount"] = .scalar(typeName: "Swift.Double")
        }
        #expect(output.contains("typealias Amount = Swift.Double"))
    }

    @Test
    func rejectsSchemaTypesShadowedByFixedOperationTypes() async {
        let collisions = [
            (
                document: "query Viewer { data }",
                schema: """
                enum Data { VALUE }
                type Query { data: Data! }
                """
            ),
            (
                document: "query Viewer($variables: Variables!) { value(variables: $variables) }",
                schema: """
                input Variables { value: String! }
                type Query { value(variables: Variables!): String! }
                """
            ),
        ]

        for collision in collisions {
            await expectCodegenError(containing: "shadows a type referenced by generated code") {
                try await runCodegen(document: collision.document, schema: collision.schema)
            }
        }
    }

    @Test(arguments: ["Swift.", "Swift::"])
    func preservesCallerControlledConformances(_ prefix: String) async throws {
        let output = try await runCodegen(
            document: """
            query Viewer {
              sendable: viewer { name }
            }
            """,
            schema: """
            type Query { viewer: Viewer! }
            type Viewer { name: String! }
            """
        ) {
            $0.output.documents.operations.responseData.conformances = [
                "\(prefix)Decodable",
                "JSONValue",
                "@unchecked \(prefix)Sendable",
            ]
        }

        #expect(output.contains("struct Sendable: \(prefix)Decodable, JSONValue, @unchecked \(prefix)Sendable"))
    }

    @Test
    func checksCodableAgainstTheSelectedResponseShape() async throws {
        let schema = "enum Status { ACTIVE } type Query { name: String! values: [Status!]! }"
        func configure(_ configuration: inout Configuration) {
            configuration.output.documents.operations.responseData.conformances = ["Codable", "Sendable"]
            configuration.output.documents.fragments.conformances = ["Codable", "Sendable"]
        }

        try await runCodegen(document: "query Viewer { values }", schema: schema, configure: configure)
        await expectCodegenError(containing: ["Synthesized encoding", "...Details"]) {
            try await runCodegen(
                document: "query Viewer { ...Details } fragment Details on Query { name }",
                schema: schema,
                configure: configure
            )
        }
    }

    @Test
    func rejectsConflictingTopLevelTypeNames() async {
        await expectCodegenError(containing: "conflicting top-level Swift type names") {
            try await runCodegen(
                document: """
                query Viewer { value }
                """,
                schema: """
                enum ViewerQuery { VALUE }
                type Query { value: ViewerQuery! }
                """
            )
        }
    }

    @Test
    func rejectsVariableThatDuplicatesExtensionsParameter() async throws {
        let schema = "type Query { value(extensions: String!): String! }"
        await expectCodegenError(containing: ["$extensions", "Viewer.graphql", "initializer"]) {
            try await runCodegen(
                document: "query Viewer($extensions: String!) { value(extensions: $extensions) }",
                schema: schema
            )
        }
        try await runCodegen(
            document: "query Viewer($input: String!) { value(extensions: $input) }",
            schema: schema
        )
    }

    @Test(arguments: ["_", "_3D_MODEL"])
    func rejectsInvalidConvertedCases(value: String) async {
        await expectCodegenError(containing: ["Status.\(value)", "invalid Swift enum case"]) {
            try await runCodegen(
                document: "query Viewer { status }",
                schema: "enum Status { \(value) } type Query { status: Status! }"
            ) {
                $0.output.schema.enums.caseConversion = .conversion(from: .macro, to: .lowerCamel)
            }
        }
    }

    @Test
    func rejectsOnlyReferencedEnumsEmptiedByFiltering() async throws {
        let schema = "enum Status { LEGACY @deprecated } type Query { status: Status! name: String! }"
        await expectCodegenError(containing: "Enum 'Status' has no cases") {
            try await runCodegen(document: "query Viewer { status }", schema: schema) {
                $0.input.deprecationPolicy = .exclude
            }
        }
        try await runCodegen(document: "query Viewer { name }", schema: schema) {
            $0.input.deprecationPolicy = .exclude
        }
        try await runCodegen(document: "query Viewer { status }", schema: schema)
    }

    @Test(arguments: ["Decodable", "Swift::Decodable"])
    func decodableOnlyOneOfOmitsEncodingRequirements(_ conformance: String) async throws {
        let source = try await runCodegen(
            document: "query Viewer($filter: Filter) { name(filter: $filter) }",
            schema: "input Filter @oneOf { id: ID } type Query { name(filter: Filter): String }",
            outputRelativePath: "SchemaTypes/Schema.swift"
        ) {
            $0.output.support.HTTPSupport = nil
            $0.output.documents.operations.variables.conformances = []
            $0.output.schema.inputObjects.conformances = [conformance]
        }
        #expect(source.contains("init(from decoder:"))
        #expect(!source.contains("func encode(to"))
    }

    @Test
    func rejectsOneOfEmptiedByDeprecationFiltering() async {
        await expectCodegenError(containing: "@oneOf input 'Filter' has no fields") {
            try await runCodegen(
                document: "query Viewer($filter: Filter) { name(filter: $filter) }",
                schema: "input Filter @oneOf { id: ID @deprecated } type Query { name(filter: Filter): String }"
            ) {
                $0.input.deprecationPolicy = .exclude
            }
        }
    }

    @Test
    func requiresPrefixForSelfReferencingAlias() async throws {
        let schema = "scalar Token type Query { token: Token! }"
        let document = "query Viewer { token }"
        await expectCodegenError(containing: ["Token", "references itself", "prefix: true"]) {
            try await runCodegen(document: document, schema: schema) {
                $0.output.schema.scalars.scalarMapping["Token"] = .scalar(typeName: "Token", module: .module(name: "Models"))
            }
        }
        let output = try await runCodegen(document: document, schema: schema, outputRelativePath: "SchemaTypes/Schema.swift") {
            $0.output.schema.scalars.scalarMapping["Token"] = .scalar(
                typeName: "Token",
                module: .module(name: "Models", prefix: true)
            )
        }
        #expect(output.contains("typealias Token = Models.Token"))
    }

    @Test
    func publicOperationsRequireOnlyExposedTypesToBePublic() async throws {
        let schema = "type Query { id: ID! name: String! }"
        await expectCodegenError(containing: ["AnyEncodable", "support.accessLevel"]) {
            try await runCodegen(document: "query Viewer { name }", schema: schema) {
                $0.output.documents.accessLevel = .public
            }
        }
        await expectCodegenError(containing: ["ID", "schema.accessLevel"]) {
            try await runCodegen(document: "query Viewer { id }", schema: schema) {
                $0.output.documents.accessLevel = .public
                $0.output.support.accessLevel = .public
            }
        }
        try await runCodegen(document: "query Viewer { name }", schema: schema) {
            $0.output.documents.accessLevel = .public
            $0.output.support.accessLevel = .public
        }
    }

    @Test(arguments: ["String", "String! = \"default\""])
    func publicInputsCannotExposeInternalWrappers(fieldType: String) async {
        await expectCodegenError(containing: ["Filter.value", "support.accessLevel"]) {
            try await runCodegen(
                document: "query Viewer($input: Filter) { value(input: $input) }",
                schema: "input Filter { value: \(fieldType) } type Query { value(input: Filter): String }"
            ) {
                $0.output.schema.accessLevel = .public
            }
        }
    }

    @Test
    func publicOneOfRequiresPublicSupportForNullableListElements() async throws {
        let document = "query Viewer($input: Filter) { value(input: $input) }"
        try await runCodegen(
            document: document,
            schema: "input Filter @oneOf { value: [String!] } type Query { value(input: Filter): String }"
        ) {
            $0.output.schema.accessLevel = .public
        }
        await expectCodegenError(containing: ["Filter.value", "support.accessLevel"]) {
            try await runCodegen(
                document: document,
                schema: "input Filter @oneOf { value: [String] } type Query { value(input: Filter): String }"
            ) {
                $0.output.schema.accessLevel = .public
            }
        }
    }

    @Test
    func rejectsEnumCaseNamesThatCollideAfterConversion() async {
        await expectCodegenError(
            containing: [
                "GraphQL enum values produce conflicting Swift case names after case conversion",
                "Direction.NORTH_WEST",
                "Direction.NORTH__WEST",
                "Swift case name: northWest",
            ]
        ) {
            try await runCodegen(
                document: "query Compass { direction }",
                schema: """
                enum Direction {
                  NORTH_WEST
                  NORTH__WEST
                }
                type Query { direction: Direction! }
                """
            ) {
                $0.output.schema.enums.caseConversion = .conversion(from: .macro, to: .lowerCamel)
            }
        }
    }

    @Test
    func rejectsSchemaTypeNamedAfterGeneratedSupportType() async {
        for typeName in ["GraphQLSingleResponseOperation", "PersistedOperationRetry"] {
            await expectCodegenError(containing: "conflicting top-level Swift type names") {
                try await runCodegen(
                    document: """
                    query Viewer { value }
                    """,
                    schema: """
                    scalar \(typeName)
                    type Query { value: \(typeName)! }
                    """
                )
            }
        }
    }

    @Test
    func acceptsCaseDistinctScalarResponseKeys() async throws {
        try await runCodegen(
            document: """
            query Viewer {
              value
              Value
            }
            """,
            schema: """
            type Query {
              value: String!
              Value: String!
            }
            """
        )
    }

    @Test
    func generatedSubscriptionRequestsCannotEnableAutomaticPersistedOperations() async throws {
        let generatedDirectory = FileManager.default.temporaryDirectory.appending(
            path: UUID().uuidString,
            directoryHint: .isDirectory
        )
        try FileManager.default.createDirectory(at: generatedDirectory, withIntermediateDirectories: true)
        defer {
            // Best-effort test cleanup; retaining a temporary directory does not affect test behavior.
            try? FileManager.default.removeItem(at: generatedDirectory)
        }

        let schemaURL = generatedDirectory.appending(path: "schema.graphqls", directoryHint: .notDirectory)
        try """
        type Query {
          version: String!
        }

        type Mutation {
          setVersion(version: String!): String!
        }

        type Subscription {
          ticks: Int!
        }
        """.write(to: schemaURL, atomically: true, encoding: .utf8)

        let operationsDirectory = generatedDirectory.appending(path: "Operations", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: operationsDirectory, withIntermediateDirectories: true)
        try """
        mutation SetVersion { setVersion(version: "2") }
        subscription Ticks { ticks }
        """.write(
            to: operationsDirectory.appending(path: "Ticks.graphql", directoryHint: .notDirectory),
            atomically: true,
            encoding: .utf8
        )

        let getSupport = generatedDirectory.appending(path: "GET/Support", directoryHint: .isDirectory)
        try await generateSubscriptionSupport(
            schemaURL: schemaURL,
            operationsDirectory: operationsDirectory,
            supportDirectory: getSupport,
            enableGETQueries: true
        )
        let getRequest = try String(
            contentsOf: getSupport.appending(path: "Support.swift"),
            encoding: .utf8
        )
        #expect(getRequest.contains("protocol GraphQLSingleResponseOperation: GraphQLOperation"))
        #expect(getRequest.contains("protocol GraphQLQuery: GraphQLSingleResponseOperation"))
        #expect(getRequest.contains("protocol GraphQLMutation: GraphQLSingleResponseOperation"))
        #expect(getRequest.contains("protocol GraphQLSubscription: GraphQLOperation"))
        #expect(getRequest.contains("func request<Operation: GraphQLSingleResponseOperation>"))
        #expect(getRequest.contains("func subscribe<Subscription: GraphQLSubscription>"))

        #expect(getRequest.contains("enum SubscriptionStrategy"))
        #expect(getRequest.contains("strategy: SubscriptionStrategy = .GET()"))
        #expect(getRequest.contains(") throws where Operation: GraphQLSingleResponseOperation"))
        #expect(getRequest.contains("private init(\n        urlRequest: URLRequest"))
        let subscriptionStrategyStart = try #require(getRequest.range(of: "enum SubscriptionStrategy"))
        let subscriptionInitializerStart = try #require(
            getRequest.range(
                of: "/// Initializes a new `GraphQLRequest` with a subscription operation",
                range: subscriptionStrategyStart.upperBound..<getRequest.endIndex
            )
        )
        let subscriptionStrategy = getRequest[
            subscriptionStrategyStart.lowerBound..<subscriptionInitializerStart.lowerBound
        ]
        #expect(!subscriptionStrategy.contains("AutomaticPersistedOperation"))

        let postSupport = generatedDirectory.appending(path: "POST/Support", directoryHint: .isDirectory)
        try await generateSubscriptionSupport(
            schemaURL: schemaURL,
            operationsDirectory: operationsDirectory,
            supportDirectory: postSupport,
            enableGETQueries: false
        )
        let postRequest = try String(
            contentsOf: postSupport.appending(path: "Support.swift"),
            encoding: .utf8
        )
        let subscriptionInitializer = try #require(
            postRequest.range(of: "/// Initializes a new `GraphQLRequest` with a subscription operation")
        )
        let subscriptionRequest = postRequest[subscriptionInitializer.lowerBound...]
        #expect(!subscriptionRequest.contains("automaticPersistedOperations"))
        #expect(subscriptionRequest.contains("automaticPersistedOperationPhase: nil"))
        #expect(subscriptionRequest.contains("self.persistedOperationRetry = nil"))

        for persistedOperations in [
            Configuration.Output.Support.HTTPSupport.PersistedOperations.registered(),
            Configuration.Output.Support.HTTPSupport.PersistedOperations.registered(
                allowUnregisteredOperations: true
            ),
            nil,
        ] {
            let variantDirectory = generatedDirectory.appending(
                path: UUID().uuidString,
                directoryHint: .isDirectory
            )

            let getVariantSupport = variantDirectory.appending(path: "GET/Support", directoryHint: .isDirectory)
            try await generateSubscriptionSupport(
                schemaURL: schemaURL,
                operationsDirectory: operationsDirectory,
                supportDirectory: getVariantSupport,
                enableGETQueries: true,
                persistedOperations: persistedOperations,
                minifyDocument: false
            )
            let getRequest = try String(
                contentsOf: getVariantSupport.appending(path: "Support.swift"),
                encoding: .utf8
            )
            let getInitializer = try #require(
                getRequest.range(of: "/// Initializes a new `GraphQLRequest` with a subscription operation")
            )
            let getSubscriptionRequest = getRequest[getInitializer.lowerBound...]
            #expect(getRequest.contains("enum SubscriptionStrategy"))
            #expect(getSubscriptionRequest.contains("strategy: SubscriptionStrategy = .GET()"))
            #expect(!getSubscriptionRequest.contains("strategy: QueryStrategy"))

            let postVariantSupport = variantDirectory.appending(path: "POST/Support", directoryHint: .isDirectory)
            try await generateSubscriptionSupport(
                schemaURL: schemaURL,
                operationsDirectory: operationsDirectory,
                supportDirectory: postVariantSupport,
                enableGETQueries: false,
                persistedOperations: persistedOperations,
                minifyDocument: false
            )
            let postRequest = try String(
                contentsOf: postVariantSupport.appending(path: "Support.swift"),
                encoding: .utf8
            )
            let postInitializer = try #require(
                postRequest.range(of: "/// Initializes a new `GraphQLRequest` with a subscription operation")
            )
            #expect(!postRequest[postInitializer.lowerBound...].contains("try self.init("))

            if case .registered(let allowUnregisteredOperations) = persistedOperations {
                let generatedOperations = try String(
                    contentsOf: operationsDirectory.appending(path: "Ticks.graphql.swift"),
                    encoding: .utf8
                )
                #expect(generatedOperations.contains("static let document"))
                #expect(!generatedOperations.contains("static let hash"))

                #expect(getRequest.contains("static var document: String { get }"))
                #expect(!getRequest.contains("static var hash: String { get }"))
                #expect(
                    getRequest.contains("useRegisteredOperation: Bool = true") == allowUnregisteredOperations
                )
                #expect(
                    postRequest.contains("useRegisteredOperation: Bool = true") == allowUnregisteredOperations
                )

                for supportDirectory in [getVariantSupport, postVariantSupport] {
                    let supportSource = try String(
                        contentsOf: supportDirectory.appending(path: "Support.swift"),
                        encoding: .utf8
                    )
                    #expect(supportSource.contains("import CryptoKit"))
                    #expect(supportSource.contains("persistedOperationHash(Operation.document)"))
                    #expect(supportSource.contains("if useRegisteredOperation") == allowUnregisteredOperations)
                    #expect(
                        supportSource.contains("self.query = useRegisteredOperation ? nil : Operation.document") ==
                            allowUnregisteredOperations
                    )
                    #expect(!supportSource.contains("Operation.hash"))
                    #expect(
                        supportSource.contains("useRegisteredOperation: Bool") == allowUnregisteredOperations
                    )
                }
            }
        }
    }

    @Test
    func scalarUsageKeepsGraphQLNames() async throws {
        let schema = "enum Bool { YES NO } type Query { flag: Boolean! choice: Bool! }"
        let output = try await runCodegen(
            document: "query Viewer { flag }",
            schema: schema,
            outputRelativePath: "SchemaTypes/Schema.swift"
        )
        #expect(!output.contains("enum Bool"))
        let flagOnly = try await runCodegen(document: "query Viewer { flag }", schema: schema)
        #expect(flagOnly.contains("let flag: Bool"))
        let both = try await runCodegen(document: "query Viewer { flag choice }", schema: schema)
        #expect(both.contains("let flag: Swift.Bool"))
        #expect(both.contains("let choice: GraphQLEnum<Bool>"))
    }

    @Test
    func qualifiesOnlyShadowedScalarMappings() async throws {
        let output = try await runCodegen(
            document: "query Viewer { date label name }",
            schema: "scalar Date scalar Label type Query { date: Date! label: Label! name: String! }",
            outputRelativePath: "SchemaTypes/Schema.swift"
        ) {
            $0.output.schema.scalars.scalarMapping = [
                "Date": .scalar(typeName: "Date", module: .module(name: "Foundation")),
                "Label": .scalar(typeName: "String", module: .module(name: "Swift")),
            ]
        }
        #expect(output.contains("typealias Date = Foundation.Date"))
        #expect(output.contains("typealias Label = String"))
    }

    @Test(arguments: ["URL", "Double"])
    func preservesReferencesToOtherGeneratedScalarsWithoutAModule(_ target: String) async throws {
        let output = try await runCodegen(
            document: "query Viewer { value alias }",
            schema: "scalar \(target) scalar Alias type Query { value: \(target)! alias: Alias! }",
            outputRelativePath: "SchemaTypes/Schema.swift"
        ) {
            $0.output.schema.scalars.scalarMapping["Alias"] = .scalar(typeName: target)
        }
        #expect(output.contains("typealias \(target) = String"))
        #expect(output.contains("typealias Alias = \(target)"))
    }

    @Test(arguments: ["Double", "Swift.Double", "Swift::Double"])
    func skipsAliasesForPassThroughSwiftScalars(_ spelling: String) async throws {
        let schema = "scalar Double scalar Bool type Query { score: Float! amount: Double! flag: Boolean! choice: Bool! }"
        let document = "query Viewer { score amount flag choice }"
        func mapScalars(_ configuration: inout Configuration) {
            configuration.output.schema.scalars.scalarMapping = [
                "Double": .scalar(typeName: spelling),
                "Bool": .scalar(typeName: "Bool", module: .module(name: "Swift", prefix: true)),
            ]
        }

        let definitions = try await runCodegen(
            document: document,
            schema: schema,
            outputRelativePath: "SchemaTypes/Schema.swift",
            configure: mapScalars
        )
        #expect(!definitions.contains("typealias Double"))
        #expect(!definitions.contains("typealias Bool"))

        let fields = try await runCodegen(document: document, schema: schema, configure: mapScalars)
        #expect(fields.contains("let score: Double"))
        #expect(fields.contains("let amount: \(spelling)"))
        #expect(fields.contains("let flag: Bool"))
        #expect(fields.contains("let choice: Bool"))

        let support = try await runCodegen(
            document: document,
            schema: schema,
            outputRelativePath: "Support/Support.swift",
            configure: mapScalars
        )
        #expect(support.contains("case number(Double)"))
        #expect(support.contains("case boolean(Bool)"))

        let unmapped = try await runCodegen(document: document, schema: schema)
        #expect(unmapped.contains("let score: Swift.Double"))
        #expect(unmapped.contains("let amount: Double"))
    }

    @Test(arguments: ["Double", "Swift.Double", "Swift::Double"])
    func qualifiesPassThroughScalarsShadowedByNestedTypes(_ spelling: String) async throws {
        let fields = try await runCodegen(
            document: "query Viewer { double: viewer { name } score amount }",
            schema: """
            scalar Double
            type Query { viewer: Viewer! score: Float! amount: Double! }
            type Viewer { name: String! }
            """
        ) {
            $0.output.schema.scalars.scalarMapping["Double"] = .scalar(typeName: spelling)
        }
        let expected = spelling == "Double" ? "Swift.Double" : spelling
        #expect(fields.contains("let score: Swift.Double"))
        #expect(fields.contains("let amount: \(expected)"))
    }

    @Test
    func usesModuleSelectorWhenNestedTypeShadowsSwift() async throws {
        let fields = try await runCodegen(
            document: "query Viewer { swift: viewer { name } amount }",
            schema: """
            scalar Double
            type Query { viewer: Viewer! amount: Double! }
            type Viewer { name: String! }
            """
        ) {
            $0.output.schema.scalars.scalarMapping["Double"] = .scalar(typeName: "Swift.Double")
        }
        #expect(fields.contains("let amount: Swift::Double"))
    }

    @Test
    func parseErrorsNameTheSource() async {
        await expectCodegenError(containing: "Viewer.graphql") {
            try await runCodegen(document: "query Viewer {", schema: "type Query { flag: Boolean }")
        }
        await expectCodegenError(containing: "schema.sdl") {
            try await runCodegen(document: "query Viewer { flag }", schema: "type Query {")
        }
    }

    @discardableResult
    private func runCodegen(
        document: String,
        schema: String,
        outputRelativePath: String = "Operations/Viewer.graphql.swift",
        configure: (inout Configuration) -> Void = { _ in }
    ) async throws -> String {
        let fixture = try CodegenFixture(schema: schema, documents: ["Viewer.graphql": document])
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        var configuration = Configuration.configuration(
            input: .input(
                schemaSource: .SDLSchemaFile(fixture.schemaURL),
                documentDirectories: [fixture.operationsDirectory]
            ),
            output: .output(
                schema: .schema(directory: fixture.schemaTypesDirectory),
                documents: .documents(directory: .directory(fixture.operationsDirectory)),
                support: .support(directory: fixture.directory.appending(path: "Support", directoryHint: .isDirectory))
            )
        )
        configure(&configuration)
        try await Codegen(configuration).run()
        return try String(
            contentsOf: fixture.directory.appending(path: outputRelativePath, directoryHint: .notDirectory),
            encoding: .utf8
        )
    }

    private func expectCodegenError(
        containing expectedDescription: String,
        operation: () async throws -> Void
    ) async {
        await expectCodegenError(containing: [expectedDescription], operation: operation)
    }

    private func expectCodegenError(
        containing expectedDescriptions: [String],
        operation: () async throws -> Void
    ) async {
        do {
            try await operation()
            Issue.record("Expected code generation to fail")
        } catch {
            for expectedDescription in expectedDescriptions {
                #expect(String(describing: error).contains(expectedDescription))
            }
        }
    }

    private func generateSubscriptionSupport(
        schemaURL: URL,
        operationsDirectory: URL,
        supportDirectory: URL,
        enableGETQueries: Bool,
        persistedOperations: Configuration.Output.Support.HTTPSupport.PersistedOperations? = .automatic,
        minifyDocument: Bool = true
    ) async throws {
        try await Codegen(
            .configuration(
                input: .input(
                    schemaSource: .SDLSchemaFile(schemaURL),
                    documentDirectories: [operationsDirectory]
                ),
                output: .output(
                    schema: .schema(
                        directory: supportDirectory
                            .deletingLastPathComponent()
                            .appending(path: "SchemaTypes", directoryHint: .isDirectory)
                    ),
                    documents: .documents(
                        operations: .operations(minifyDocument: minifyDocument)
                    ),
                    support: .support(
                        directory: supportDirectory,
                        HTTPSupport: .httpSupport(
                            enableGETQueries: enableGETQueries,
                            persistedOperations: persistedOperations,
                            subscriptionSupport: true
                        )
                    )
                )
            )
        ).run()
    }

    private func verifyOutputFile(_ outputFile: OutputFile, generatedDirectory: URL) throws {
        let expectedFileURL = expectedDirectory.appending(
            path: outputFile.relativePath,
            directoryHint: .notDirectory
        )
        #expect(FileManager.default.fileExists(atPath: expectedFileURL.path(percentEncoded: false)))
        let outputFileURL = generatedDirectory.appending(
            path: outputFile.relativePath,
            directoryHint: .notDirectory
        )
        #expect(FileManager.default.fileExists(atPath: outputFileURL.path(percentEncoded: false)))
        let expectedFileContents = try String(contentsOf: expectedFileURL, encoding: .utf8)
        let outputFileContents = try String(contentsOf: outputFileURL, encoding: .utf8)
        #expect(expectedFileContents == outputFileContents)
    }
}

enum OutputFile: String, CaseIterable {
    case StateChangedSubscription
    case NodeQuery
    case SetStateMutation
    case Schema
    case Support

    var relativePath: String {
        switch self {
        case .StateChangedSubscription:
            "Operations/StateChangedSubscription.graphql.swift"
        case .NodeQuery: "Operations/NodeQuery.graphql.swift"
        case .SetStateMutation: "Operations/SetStateMutation.graphql.swift"
        case .Schema: "SchemaTypes/Schema.swift"
        case .Support: "Support/Support.swift"
        }
    }
}
