import Foundation
import GraphQLCodegen
import Testing

struct DocumentGenerationTests {
    @Test
    func preservesExecutableDescriptionsAsDocumentation() async throws {
        let output = try await CodegenFixture.generate(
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
            """,
        ) {
            $0.output.documents.operations.minifyDocument = true
        }

        #expect(
            output.contains(
                "/// Loads the **viewer**.\n" +
                    "/// \n" +
                    "/// Use this operation for profile screens.\n" +
                    "struct ViewerQuery",
            ),
        )
        #expect(
            output.contains(
                "    /// - Parameters:\n" +
                    "    ///   - includeName: Include the viewer's `name`.\n" +
                    "    init(",
            ),
        )
        #expect(
            output.contains(
                "        /// Include the viewer's `name`.\n" +
                    "        let includeName: Bool",
            ),
        )
        #expect(output.contains("""
        /// Shared viewer fields.
        struct ViewerFields
        """))
        #expect(
            output.contains(
                "static let document = #\"\"\"\n" +
                    "    query Viewer($includeName:Boolean!){viewer{...ViewerFields}}" +
                    "fragment ViewerFields on Viewer{name@include(if:$includeName)}",
            ),
        )
    }

    @Test
    func documentsRenamedParametersByTheirLocalNames() async throws {
        let output = try await CodegenFixture.generate(
            document: """
            query Viewer("Start offset." $self: Int!, "End offset." $self_: Int!) {
              count(start: $self, end: $self_)
            }
            """,
            schema: "type Query { count(start: Int!, end: Int!): Int! }",
        )
        #expect(output.contains("///   - self_: Start offset."))
        #expect(output.contains("///   - self__: End offset."))
    }

    @Test
    func preservesDocumentFormattingByDefault() async throws {
        let output = try await CodegenFixture.generate(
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
            """,
        )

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
                """##,
            ),
        )
        #expect(!output.contains("query Viewer{viewer{id name}}"))
    }

    @Test
    func rendersNestedDefaultsWithoutOpeningSwiftComments() async throws {
        let output = try await CodegenFixture.generate(
            document: #"""
            query Viewer($input: Input = {values: ["a\"b\n/*/", """
                first
                second
                """, null]}) { value(input: $input) }
            """#,
            schema: "input Input { values: [String] } type Query { value(input: Input): Int }",
        )
        #expect(output.contains(#"/* { values: ["a\"b\n/ * /", "first\nsecond", null] } */"#))
    }

    @Test
    func preservesSignificantBytesInUnminifiedDocuments() async throws {
        let schema = "type Query { value: Int! }"
        let crlf = try await CodegenFixture.generate(document: "query Value {\r\n  value\r\n}", schema: schema) {
            $0.output.documents.operations.minifyDocument = false
        }
        #expect(crlf.contains(#"static let document = "query Value {\r\n  value\r\n}""#))

        let whitespace = try await CodegenFixture.generate(document: "query Value {\n  \n  value\n}", schema: schema) {
            $0.output.documents.operations.minifyDocument = false
        }
        #expect(whitespace.contains("    query Value {\n      \n      value\n    }"))
    }

    @Test
    func usesCaseLevelIndirectionForRecursiveInputObjects() async throws {
        let output = try await CodegenFixture.generate(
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
            outputRelativePath: "Support/Support.swift",
        )

        #expect(!output.contains("indirect enum GraphQLNullable"))
        #expect(output.contains("indirect case value(T)"))
    }

    @Test
    func groupsFieldDeprecationsInSelectionOrder() async throws {
        let output = try await CodegenFixture.generate(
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
            """,
        )

        for type in ["Jedi", "Human", "Droid"] {
            let declaration = try #require(output.range(of: "struct \(type):"))
            let fields = output[declaration.upperBound...].prefix { $0 != "}" }
            #expect(fields.contains("let name: String"))
            #expect(fields.contains(#"message: "Jedi.legacy, Droid.legacy: Use model. Human.legacy: Use id""#))
        }
        #expect(!output.contains("var legacy:"))
        #expect(!output.contains("var name:"))
    }

    @Test(arguments: [
        "info: __schema { queryType { name } }",
        #"__type(name: "Query") { name }"#,
    ])
    func diagnosesSchemaIntrospectionInClientOperations(selection: String) async {
        await expectCodegenError(containing: "unsupported in generated client operations") {
            try await CodegenFixture.generate(document: "query Viewer { \(selection) }", schema: "type Query { value: String }")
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
            ],
        ) {
            try await CodegenFixture.generate(
                document: """
                query First { first }
                query Second { second }
                """,
                schema: """
                type Query { value: String! }
                """,
            )
        }
    }

    @Test
    func checksSharedFragmentVariablesForEachOperation() async throws {
        let fixture = try CodegenFixture(
            schema: """
            type Query { result: Result! }
            union Result = User | Post
            type User { name: String! }
            type Post { id: ID! }
            """,
            documents: [
                "Queries.graphql": """
                query First($show: Boolean!) { result { ...Both } }
                query Second { result { ...Both } }
                """,
                "Details.graphql": """
                fragment Both on Result { ...Details ... on Post { id } } # 🌙\r
                fragment Details on Result { ... on User { name @include(if: $show) } }
                """,
            ],
        )
        defer { try? FileManager.default.removeItem(at: fixture.directory) }

        await expectCodegenError(
            containing: [
                "Operation: Second",
                "Variable \"$show\" is not defined",
                "Details.graphql:2:62",
                "Queries.graphql:2:1",
            ],
        ) {
            try await Codegen(.configuration(
                input: .input(
                    schemaSource: .SDLSchemaFile(fixture.schemaURL),
                    documentDirectories: [fixture.operationsDirectory],
                ),
                output: .output(
                    schema: .schema(directory: fixture.schemaTypesDirectory),
                    documents: .documents(),
                    support: .support(directory: fixture.directory),
                ),
            )).run()
        }
    }

    @Test
    func parseErrorsNameTheSource() async {
        await expectCodegenError(containing: "Viewer.graphql") {
            try await CodegenFixture.generate(document: "query Viewer {", schema: "type Query { flag: Boolean }")
        }
        await expectCodegenError(containing: "schema.sdl") {
            try await CodegenFixture.generate(document: "query Viewer { flag }", schema: "type Query {")
        }
    }
}
