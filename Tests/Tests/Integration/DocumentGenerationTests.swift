import Foundation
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
            """
        ) {
            $0.output.documents.operations.minifyDocument = true
        }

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
            """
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
                """##
            )
        )
        #expect(!output.contains("query Viewer{viewer{id name}}"))
    }

    @Test
    func rendersNestedDefaultsWithoutOpeningSwiftComments() async throws {
        let output = try await CodegenFixture.generate(
            document: #"query Viewer($input: Input = {values: ["a\"b\n/*/"]}) { value(input: $input) }"#,
            schema: "input Input { values: [String] } type Query { value(input: Input): Int }"
        )
        #expect(output.contains(#"/* {values: ["a\"b\n/ * /"]} */"#))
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
            outputRelativePath: "Support/Support.swift"
        )

        #expect(!output.contains("indirect enum GraphQLNullable"))
        #expect(output.contains("indirect case value(T)"))
    }

    @Test
    func rendersRepeatedSelectionsInEachOperationScope() async throws {
        let output = try await CodegenFixture.generate(
            document: """
            query First { result(id: "1") { __typename ... on User { name } } }
            query Second($id: ID!) { result(id: $id) { __typename ... on User { name } } }
            """,
            schema: """
            type Query { result(id: ID!): SearchResult! }
            union SearchResult = User | Team
            type User { name: String! }
            type Team { id: ID! }
            """
        )

        #expect(output.contains("extension FirstQuery.Data.Result {"))
        #expect(output.contains("extension SecondQuery.Data.Result {"))
        #expect(output.contains(#"query First { result(id: "1")"#))
        #expect(output.contains("query Second($id: ID!) { result(id: $id)"))
    }

    @Test
    func preservesExactFieldDescriptionsAcrossAliasedSelections() async throws {
        let output = try await CodegenFixture.generate(
            document: """
            query First { value: first }
            query Second { value: second }
            """,
            schema: #"""
            type Query {
              "Caf\u00e9" first: String!
              "Cafe\u0301" second: String!
            }
            """#
        )

        #expect(output.utf8.contains("/// Caf\u{e9}".utf8))
        #expect(output.utf8.contains("/// Cafe\u{301}".utf8))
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
            """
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
            ]
        ) {
            try await CodegenFixture.generate(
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
    func parseErrorsNameTheSource() async {
        await expectCodegenError(containing: "Viewer.graphql") {
            try await CodegenFixture.generate(document: "query Viewer {", schema: "type Query { flag: Boolean }")
        }
        await expectCodegenError(containing: "schema.sdl") {
            try await CodegenFixture.generate(document: "query Viewer { flag }", schema: "type Query {")
        }
    }
}
