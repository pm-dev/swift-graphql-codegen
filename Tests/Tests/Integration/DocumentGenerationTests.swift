import Foundation
import GraphQLCodegen
import Testing

struct DocumentGenerationTests {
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
            try await Codegen(fixture.configuration).run()
        }
    }
}
