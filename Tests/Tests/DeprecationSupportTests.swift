import Foundation
import Testing
@testable import GraphQLCodegen

struct DeprecationSupportTests {
    private let schema = """
    directive @format(
      old: String @deprecated(reason: "Use style.")
      style: String
    ) on FIELD

    enum SearchOrder {
      OLD @deprecated(reason: "Use NEW.")
      NEW
    }

    input SearchInput {
      old: String @deprecated(reason: "Use newValue.")
      newValue: String
    }

    type Query {
      oldField: String @deprecated(reason: "Use search.")
      search(
        input: SearchInput
        old: String @deprecated(reason: "Use new.")
        new: String
        order: SearchOrder
      ): String!
    }
    """

    @Test(arguments: [
        "query Search { oldField }",
        #"query Search { search(old: "value") }"#,
        #"query Search { search @format(old: "legacy") }"#,
        #"query Search { search(input: { old: "value" }) }"#,
        "query Search { search(order: OLD) }",
    ])
    func rejectsDeprecatedUsageWhenExcluded(document: String) async {
        await #expect(throws: DeprecationUsageValidator.ExcludedUsageError.self) {
            try await CodegenFixture.generate(document: document, schema: schema) {
                $0.input.deprecationPolicy = .exclude
            }
        }
    }

    @Test(arguments: [false, true])
    func rejectsDeprecatedUsageFromJSONSchema(isGraphQLResponse: Bool) async throws {
        let fixture = try CodegenFixture(
            schema: schema,
            documents: ["Search.graphql": #"query Search { search(old: "value") }"#],
        )
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let graphQLJS = try GraphQLJS()
        let introspection = try graphQLJS.convertSDLSchema(schema)
        let schemaJSONURL = fixture.directory.appending(path: "schema.json", directoryHint: .notDirectory)
        let schemaJSON = isGraphQLResponse ? "{\"data\":\(introspection.text)}" : introspection.text
        try schemaJSON.write(to: schemaJSONURL, atomically: true, encoding: .utf8)
        var configuration = fixture.configuration
        configuration.input.schemaSource = .JSONSchemaFile(schemaJSONURL)
        configuration.input.deprecationPolicy = .exclude

        await #expect(throws: DeprecationUsageValidator.ExcludedUsageError.self) {
            try await Codegen(configuration).run()
        }
    }

    @Test
    func excludesDeprecatedInputObjectPropertiesAndEnumCases() async throws {
        let generatedSchema = try await CodegenFixture.generate(
            document: """
            query Search($input: SearchInput, $order: SearchOrder) {
              search(input: $input, order: $order)
            }
            """,
            schema: schema,
            outputRelativePath: "SchemaTypes/Schema.swift",
        ) {
            $0.input.deprecationPolicy = .exclude
        }
        #expect(!generatedSchema.contains("old"))
        #expect(generatedSchema.contains("newValue"))
        #expect(!generatedSchema.contains("OLD"))
        #expect(generatedSchema.contains("NEW"))
    }
}
