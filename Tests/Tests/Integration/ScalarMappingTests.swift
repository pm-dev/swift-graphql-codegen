import GraphQLCodegen
import Testing

struct ScalarMappingTests {
    @Test
    func requiresExplicitModuleWhenNestedTypeShadowsQualifier() async throws {
        let schema = "scalar Date type Query { createdAt: Date! viewer: Query! name: String! }"
        let document = "query Viewer { createdAt foundation: viewer { name } }"
        await expectCodegenError(containing: ["Foundation", "Date", "foundation", "prefix: true"]) {
            try await CodegenFixture.generate(document: document, schema: schema) {
                $0.output.documents.importedModules = ["Foundation"]
                $0.output.schema.scalars.scalarMapping["Date"] = .scalar(typeName: "Foundation.Date")
            }
        }
        let fields = try await CodegenFixture.generate(document: document, schema: schema) {
            $0.output.schema.scalars.scalarMapping["Date"] = .scalar(
                typeName: "Date",
                module: .module(name: "Foundation", prefix: true),
            )
        }
        #expect(fields.contains("let createdAt: Foundation::Date"))
    }

    @Test(arguments: ["JSONValue", "Payload"])
    func requiresPrefixForImportedTypeHiddenBySupport(_ name: String) async throws {
        let schema = "scalar \(name) type Query { payload: \(name)! }"
        let document = "query Viewer { payload }"
        await expectCodegenError(containing: ["JSONValue", "Models", name, "prefix: true"]) {
            try await CodegenFixture.generate(document: document, schema: schema) {
                $0.output.schema.scalars.scalarMapping[name] = .scalar(typeName: "JSONValue", module: .module(name: "Models"))
            }
        }
        let direct = name == "JSONValue"
        let source = try await CodegenFixture.generate(
            document: document,
            schema: schema,
            outputRelativePath: direct ? "Operations/Viewer.graphql.swift" : "SchemaTypes/Schema.swift",
        ) {
            $0.output.schema.scalars.scalarMapping[name] = .scalar(
                typeName: "JSONValue",
                module: .module(name: "Models", prefix: true),
            )
        }
        #expect(source.contains(direct ? "let payload: Models.JSONValue" : "typealias Payload = Models.JSONValue"))
    }

    @Test(arguments: ["Double", "Int64", "Date", "UserID"])
    func requiresQualificationForShadowedScalars(_ name: String) async {
        let schema = "scalar \(name) type Query { value: \(name)! viewer: Query! }"
        let key = name.prefix(1).lowercased() + name.dropFirst()
        for document in [
            "query Viewer { value \(key): viewer { value } }",
            "query Viewer { ...\(name) } fragment \(name) on Query { value }",
        ] {
            await expectCodegenError(containing: [name, "shadows", "Qualify the scalar mapping"]) {
                try await CodegenFixture.generate(document: document, schema: schema) {
                    $0.output.schema.scalars.scalarMapping[name] = .scalar(typeName: name)
                }
            }
        }
    }

    @Test
    func allowsMappingsToGeneratedSupportTypes() async throws {
        let fields = try await CodegenFixture.generate(
            document: "query Viewer { payload }",
            schema: "scalar JSONValue type Query { payload: JSONValue! }",
        ) {
            $0.output.documents.modelConformances = ["Sendable"]
            $0.output.schema.scalars.scalarMapping["JSONValue"] = .scalar(typeName: "JSONValue")
        }
        #expect(fields.contains("let payload: JSONValue"))
    }

    @Test
    func avoidsHidingUnqualifiedScalarWithFragmentKey() async throws {
        let fields = try await CodegenFixture.generate(
            document: "query Viewer { ...Details } fragment Details on Query { id }",
            schema: "scalar Key type Query { id: Key! }",
        ) {
            $0.output.schema.scalars.scalarMapping["Key"] = .scalar(typeName: "Key")
        }
        #expect(fields.contains("enum Key_ { case details }"))
        #expect(fields.contains("func fragment(_: Details.Key_) -> Details"))
        #expect(fields.contains("let id: Key"))
    }

    @Test(arguments: [("UserID", "UserID"), ("Models", "Models.UserID")])
    func decodesScalarHiddenByAProperty(property: String, type: String) async throws {
        let fields = try await CodegenFixture.generate(
            document: """
            query Viewer($show: Boolean!) { \(property): id ...Details @include(if: $show) }
            fragment Details on Query { id }
            """,
            schema: "scalar UserID type Query { id: UserID! }",
        ) {
            $0.output.documents.importedModules = ["Models"]
            $0.output.schema.scalars.scalarMapping["UserID"] = .scalar(typeName: type)
        }
        #expect(fields.contains("typealias __Decoded_\(property) = \(type)"))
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
    func importsUnshadowedScalarWithoutATypealias() async throws {
        let fields = try await CodegenFixture.generate(
            document: "query Viewer { token }",
            schema: "scalar Token type Query { token: Token! }",
        ) {
            $0.output.schema.scalars.scalarMapping["Token"] = .scalar(typeName: "Token", module: .module(name: "Models"))
        }
        #expect(fields.contains("import Models"))
        #expect(fields.contains("let token: Token"))
    }

    @Test(arguments: [
        ("Operations/Viewer.graphql.swift", "let date: Foundation.Date"),
        ("SchemaTypes/Schema.swift", "since: Foundation.Date"),
    ])
    func usesQualifiedScalarInInputsAndResponses(path: String, expected: String) async throws {
        let schema = """
        scalar Date
        input Filter { since: Date! }
        type Query { date(filter: Filter!): Date! }
        """
        let document = "query Viewer($filter: Filter!) { ...Date } fragment Date on Query { date(filter: $filter) }"
        let output = try await CodegenFixture.generate(document: document, schema: schema, outputRelativePath: path) {
            $0.output.schema.scalars.scalarMapping["Date"] = .scalar(
                typeName: "Date",
                module: .module(name: "Foundation", prefix: true),
            )
        }
        #expect(output.contains("import Foundation"))
        #expect(output.contains(expected))
    }

    @Test
    func requiresQualificationWhenVariablesHideAScalar() async throws {
        let schema = "scalar Variables type Query { value(id: Variables!): String! }"
        let document = "query Viewer($id: Variables!) { value(id: $id) }"
        await expectCodegenError(containing: ["Variables", "Operation variable: id", "Qualify the scalar mapping"]) {
            try await CodegenFixture.generate(document: document, schema: schema) {
                $0.output.schema.scalars.scalarMapping["Variables"] = .scalar(typeName: "Variables")
            }
        }
        let fields = try await CodegenFixture.generate(document: document, schema: schema) {
            $0.output.documents.importedModules = ["Models"]
            $0.output.schema.scalars.scalarMapping["Variables"] = .scalar(typeName: "Models.Variables")
        }
        #expect(fields.contains("let id: Models.Variables"))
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
        #expect(fields.contains("let choice: Swift.Bool"))
    }
}
