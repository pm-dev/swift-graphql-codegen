import GraphQLCodegen
import Testing

struct ScalarMappingTests {
    @Test
    func usesAliasWhenOnlyTheModuleIsShadowed() async throws {
        let fields = try await CodegenFixture.generate(
            document: "query Viewer { createdAt foundation: viewer { createdAt } }",
            schema: "scalar Date type Query { createdAt: Date! viewer: Query! }",
        ) {
            $0.output.schema.importedModules = ["Foundation"]
            $0.output.schema.scalars.scalarMapping["Date"] = .scalar(typeName: "Foundation.Date")
        }
        #expect(fields.contains("let createdAt: Date"))
        #expect(!fields.contains("import Foundation"))
    }

    @Test(arguments: [
        ("query Viewer { createdAt date: viewer { name } }", "shadows a type referenced"),
        ("query Viewer { viewer { date: viewer { createdAt } } }", "shadows a type referenced"),
        ("query Viewer { ...Date } fragment Date on Query { createdAt }", "conflicting top-level Swift type names"),
    ])
    func rejectsHiddenSchemaAliasesEvenWithPrefix(document: String, diagnostic: String) async {
        await expectCodegenError(containing: ["Date", diagnostic]) {
            try await CodegenFixture.generate(
                document: document,
                schema: "scalar Date type Query { createdAt: Date! viewer: Query! name: String! }",
            ) {
                $0.output.schema.scalars.scalarMapping["Date"] = .scalar(
                    typeName: "Date",
                    module: .module(name: "Foundation", prefix: true),
                )
            }
        }
    }

    @Test
    func scalarShadowingIsLocalToEachResponseCase() async throws {
        let schema = """
        scalar Double
        type Query { result: SearchResult! }
        union SearchResult = Person | Bot
        type Person { profile: Person! name: String! score: Double! }
        type Bot { score: Double! }
        """
        func generate(scoreOn type: String) async throws -> String {
            try await CodegenFixture.generate(
                document: "query Viewer { result { ... on Person { double: profile { name } } ... on \(type) { score } } }",
                schema: schema,
            ) {
                $0.output.schema.scalars.scalarMapping["Double"] = .scalar(typeName: "Double")
            }
        }
        let fields = try await generate(scoreOn: "Bot")
        #expect(fields.contains("let score: Double"))
        await expectCodegenError(containing: ["Double", "Response key: score"]) {
            _ = try await generate(scoreOn: "Person")
        }
    }

    @Test
    func mapsScalarToNestedFragmentType() async throws {
        let schema = try await CodegenFixture.generate(
            document: "query Viewer { payload ...Profile } fragment Profile on Query { details { name } }",
            schema: "scalar Payload type Query { payload: Payload! details: Query! name: String! }",
            outputRelativePath: "SchemaTypes/Schema.swift",
        ) {
            $0.output.schema.scalars.scalarMapping["Payload"] = .scalar(typeName: "Profile.Details")
        }
        #expect(schema.contains("typealias Payload = Profile.Details"))
    }

    @Test
    func importedAliasTargetsRequireQualificationWhenShadowed() async throws {
        let schema = "scalar Payload type Query { payload: Payload! }"
        let document = "query Viewer { ...Models } fragment Models on Query { payload }"
        func generate(_ mapping: Configuration.Output.Schema.Scalars.Scalar) async throws -> String {
            try await CodegenFixture.generate(
                document: document,
                schema: schema,
                outputRelativePath: "SchemaTypes/Schema.swift",
            ) {
                $0.output.schema.importedModules = ["Models"]
                $0.output.schema.scalars.scalarMapping["Payload"] = mapping
            }
        }
        await expectCodegenError(containing: ["Payload", "Models", "JSONValue", "prefix: true"]) {
            _ = try await generate(.scalar(typeName: "JSONValue", module: .module(name: "Models")))
        }
        await expectCodegenError(containing: ["Payload", "Models::JSONValue"]) {
            _ = try await generate(.scalar(typeName: "Models.JSONValue"))
        }
        let source = try await generate(.scalar(typeName: "Models::JSONValue"))
        #expect(source.contains("typealias Payload = Models::JSONValue"))
    }

    @Test(arguments: ["Double", "Int64", "UserID"])
    func requiresQualificationForShadowedScalars(_ name: String) async {
        let schema = "scalar \(name) type Query { value: \(name)! viewer: Query! }"
        let key = name.prefix(1).lowercased() + name.dropFirst()
        for document in [
            "query Viewer { value \(key): viewer { value } }",
            "query Viewer { ...\(name) } fragment \(name) on Query { value }",
        ] {
            await expectCodegenError(containing: [name, "shadows", "standard library", "rename"]) {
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

    @Test(arguments: ["id", "viewer { id }"])
    func avoidsHidingUnqualifiedScalarWithFragmentKey(_ selection: String) async throws {
        let fields = try await CodegenFixture.generate(
            document: """
            query Viewer { ...Details ...Summary }
            fragment Details on Query { \(selection) }
            fragment Summary on Query { name }
            """,
            schema: "scalar Key type Query { id: Key! name: String! viewer: Query! }",
        ) {
            $0.output.schema.scalars.scalarMapping["Key"] = .scalar(typeName: "Key")
        }
        #expect(fields.contains("enum Key_ { case details }"))
        #expect(fields.contains("func fragment(_: Details.Key_) -> Details"))
        #expect(fields.contains("let id: Key"))
        #expect(fields.contains("func fragment(_: Summary.Key) -> Summary"))
    }

    @Test
    func decodesPassThroughScalarHiddenByAProperty() async throws {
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
        #expect(fields.contains("decode(__Decoded_UserID.self, forKey: .UserID)"))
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
    func preservesPublicAliasesForImportedScalars() async throws {
        let schema = try await CodegenFixture.generate(
            document: "query Viewer { createdAt token link }",
            schema: "scalar Date scalar Token scalar URL type Query { createdAt: Date! token: Token! link: URL! }",
            outputRelativePath: "SchemaTypes/Schema.swift",
        ) {
            $0.output.schema.accessLevel = .public
            $0.output.schema.scalars.scalarMapping = [
                "URL": .scalar(typeName: "URL"),
                "Date": .scalar(typeName: "Date", module: .module(name: "Foundation")),
                "Token": .scalar(typeName: "Token", module: .module(name: "Models", prefix: true)),
            ]
        }
        #expect(schema.contains("import Foundation"))
        #expect(schema.contains("import Models"))
        #expect(schema.contains("public typealias URL = Foundation::URL"))
        #expect(schema.contains("public typealias Date = Foundation::Date"))
        #expect(schema.contains("public typealias Token = Models::Token"))
    }

    @Test
    func rejectsPublicDocumentExposingInternalAlias() async {
        await expectCodegenError(containing: ["internal schema type 'Date'", "schema.accessLevel"]) {
            try await CodegenFixture.generate(
                document: "query Viewer { createdAt }",
                schema: "scalar Date type Query { createdAt: Date! }",
            ) {
                $0.output.documents.accessLevel = .public
                $0.output.support.accessLevel = .public
                $0.output.schema.scalars.scalarMapping["Date"] = .scalar(
                    typeName: "Date",
                    module: .module(name: "Foundation", prefix: true),
                )
            }
        }
    }

    @Test
    func rejectsPassThroughScalarHiddenByVariables() async {
        await expectCodegenError(containing: ["Variables", "Operation variable: id", "rename"]) {
            try await CodegenFixture.generate(
                document: "query Viewer($id: Variables!) { value(id: $id) }",
                schema: "scalar Variables type Query { value(id: Variables!): String! }",
            ) {
                $0.output.schema.scalars.scalarMapping["Variables"] = .scalar(typeName: "Variables")
            }
        }
    }

    @Test(arguments: ["Double", "Int64"])
    func qualifiedPassThroughScalarsSurviveShadowing(_ name: String) async throws {
        let fields = try await CodegenFixture.generate(
            document: "query Viewer { value \(name): viewer { value } }",
            schema: "scalar \(name) type Query { value: \(name)! viewer: Query! }",
        ) {
            $0.output.schema.scalars.scalarMapping[name] = .scalar(typeName: "Swift.\(name)")
        }
        #expect(fields.contains("let value: Swift::\(name)"))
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

    @Test(arguments: [
        ("Double", "Double"),
        ("Swift.Double", "Swift::Double"),
        ("Swift::Double", "Swift::Double"),
    ])
    func skipsAliasesForPassThroughSwiftScalars(spelling: String, expected: String) async throws {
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
        #expect(fields.contains("let amount: \(expected)"))
        #expect(fields.contains("let flag: Bool"))
        #expect(fields.contains("let choice: Swift::Bool"))
    }
}
