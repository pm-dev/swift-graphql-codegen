import GraphQLCodegen
import Testing

struct ScalarMappingTests {
    @Test
    func rejectsShadowedExternalScalarTypes() async {
        let schema = "scalar UserID type Query { id: UserID! viewer: Query! }"
        await expectCodegenError(containing: ["UserID", "userID", "shadows"]) {
            try await CodegenFixture.generate(document: "query Viewer { id userID: viewer { id } }", schema: schema) {
                $0.output.schema.scalars.scalarMapping["UserID"] = .scalar(typeName: "UserID")
            }
        }
        await expectCodegenError(containing: ["UserID", "Fragment", "shadows"]) {
            try await CodegenFixture.generate(
                document: "query Viewer { ...UserID } fragment UserID on Query { id }",
                schema: schema,
            ) {
                $0.output.schema.scalars.scalarMapping["UserID"] = .scalar(typeName: "UserID")
            }
        }
    }

    @Test
    func decodesExternalScalarHiddenByAProperty() async throws {
        let fields = try await CodegenFixture.generate(
            document: """
            query Viewer($show: Boolean!) { UserID: id ...Details @include(if: $show) }
            fragment Details on Query { id }
            """,
            schema: "scalar UserID type Query { id: UserID! }",
        ) {
            $0.output.schema.scalars.scalarMapping["UserID"] = .scalar(typeName: "UserID")
        }
        #expect(fields.contains("typealias __Decoded_UserID = UserID"))
        #expect(!fields.contains("Swift.UserID"))
    }

    @Test
    func scalarUsageKeepsGraphQLNames() async throws {
        let schema = "enum Bool { YES NO } type Query { flag: Boolean! choice: Bool! }"
        let output = try await CodegenFixture.generate(
            document: "query Viewer { flag }",
            schema: schema,
            outputRelativePath: "SchemaTypes/Schema.swift",
        )
        #expect(!output.contains("enum Bool"))
        let flagOnly = try await CodegenFixture.generate(document: "query Viewer { flag }", schema: schema)
        #expect(flagOnly.contains("let flag: Bool"))
        let both = try await CodegenFixture.generate(document: "query Viewer { flag choice }", schema: schema)
        #expect(both.contains("let flag: Swift.Bool"))
        #expect(both.contains("let choice: GraphQLEnum<Bool>"))
    }

    @Test
    func qualifiesOnlyShadowedScalarMappings() async throws {
        let output = try await CodegenFixture.generate(
            document: "query Viewer { date label name }",
            schema: "scalar Date scalar Label type Query { date: Date! label: Label! name: String! }",
            outputRelativePath: "SchemaTypes/Schema.swift",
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
        let output = try await CodegenFixture.generate(
            document: "query Viewer { value alias }",
            schema: "scalar \(target) scalar Alias type Query { value: \(target)! alias: Alias! }",
            outputRelativePath: "SchemaTypes/Schema.swift",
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

        let definitions = try await CodegenFixture.generate(
            document: document,
            schema: schema,
            outputRelativePath: "SchemaTypes/Schema.swift",
            configure: mapScalars,
        )
        #expect(!definitions.contains("typealias Double"))
        #expect(!definitions.contains("typealias Bool"))

        let fields = try await CodegenFixture.generate(document: document, schema: schema, configure: mapScalars)
        #expect(fields.contains("let score: Double"))
        #expect(fields.contains("let amount: \(spelling)"))
        #expect(fields.contains("let flag: Bool"))
        #expect(fields.contains("let choice: Bool"))
    }
}
