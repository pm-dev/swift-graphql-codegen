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

    @Test(arguments: ["Profile", "Swift", "Foundation"])
    func mapsScalarToNestedFragmentType(_ fragment: String) async throws {
        let schema = try await CodegenFixture.generate(
            document: "query Viewer { payload ...\(fragment) } fragment \(fragment) on Query { details { name } }",
            schema: "scalar Payload type Query { payload: Payload! details: Query! name: String! }",
            outputRelativePath: "SchemaTypes/Schema.swift",
        ) {
            $0.output.documents.importedModules = ["Foundation"]
            $0.output.schema.scalars.scalarMapping["Payload"] = .scalar(typeName: "\(fragment).Details")
        }
        #expect(schema.contains("typealias Payload = \(fragment).Details"))
        #expect(!schema.contains("import Foundation"))
    }

    @Test
    func explicitModuleSelectorBypassesFragmentName() async throws {
        let schema = try await CodegenFixture.generate(
            document: "query Viewer { createdAt ...Foundation } fragment Foundation on Query { name }",
            schema: "scalar Timestamp type Query { createdAt: Timestamp! name: String! }",
            outputRelativePath: "SchemaTypes/Schema.swift",
        ) {
            $0.output.documents.importedModules = ["Foundation"]
            $0.output.schema.scalars.scalarMapping["Timestamp"] = .scalar(typeName: "Foundation::Date")
        }
        #expect(schema.contains("import Foundation"))
        #expect(schema.contains("typealias Timestamp = Foundation::Date"))
    }

    @Test(arguments: ["Data", "Variables"])
    func usesAliasesWhenOperationTypesHideTheModule(_ module: String) async throws {
        let fields = try await CodegenFixture.generate(
            document: "query Viewer($id: UserID!) { user(id: $id) }",
            schema: "scalar UserID type Query { user(id: UserID!): UserID! }",
        ) {
            $0.output.schema.scalars.scalarMapping["UserID"] = .scalar(
                typeName: "UserID",
                module: .module(name: module, prefix: true),
            )
        }
        #expect(!fields.contains("import \(module)"))
        #expect(fields.contains("let id: UserID"))
        #expect(fields.contains("let user: UserID"))
    }

    @Test
    func requiresPrefixForImportedTypeHiddenBySupport() async throws {
        let schema = "scalar Payload type Query { payload: Payload! }"
        let document = "query Viewer { payload }"
        await expectCodegenError(containing: ["JSONValue", "Models", "Payload", "prefix: true"]) {
            try await CodegenFixture.generate(document: document, schema: schema) {
                $0.output.schema.scalars.scalarMapping["Payload"] = .scalar(
                    typeName: "JSONValue",
                    module: .module(name: "Models"),
                )
            }
        }
        let source = try await CodegenFixture.generate(
            document: document,
            schema: schema,
            outputRelativePath: "SchemaTypes/Schema.swift",
        ) {
            $0.output.schema.scalars.scalarMapping["Payload"] = .scalar(
                typeName: "JSONValue",
                module: .module(name: "Models", prefix: true),
            )
        }
        #expect(source.contains("typealias Payload = Models::JSONValue"))
    }

    @Test
    func rejectsAliasThatConflictsWithSupport() async {
        await expectCodegenError(containing: ["conflicting top-level Swift type names", "Generated support type: JSONValue"]) {
            try await CodegenFixture.generate(
                document: "query Viewer { payload }",
                schema: "scalar JSONValue type Query { payload: JSONValue! }",
            ) {
                $0.output.schema.scalars.scalarMapping["JSONValue"] = .scalar(
                    typeName: "JSONValue",
                    module: .module(name: "Models", prefix: true),
                )
            }
        }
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
    func fragmentKeyDoesNotHideAnAliasTargetInTheSchema() async throws {
        let fields = try await CodegenFixture.generate(
            document: "query Viewer { ...Details } fragment Details on Query { id }",
            schema: "scalar UserID type Query { id: UserID! }",
        ) {
            $0.output.schema.importedModules = ["Key"]
            $0.output.schema.scalars.scalarMapping["UserID"] = .scalar(typeName: "Key.UserID")
        }
        #expect(fields.contains("let id: UserID"))
        #expect(fields.contains("func fragment(_: Details.Key) -> Details"))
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
            $0.output.schema.importedModules = ["Foundation"]
            $0.output.schema.scalars.scalarMapping = [
                "URL": .scalar(typeName: "URL"),
                "Date": .scalar(typeName: "Date", module: .module(name: "Foundation")),
                "Token": .scalar(typeName: "Token", module: .module(name: "Models", prefix: true)),
            ]
        }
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
    func rejectsShadowedVariableTypes() async {
        let schema = "scalar Variables type Query { value(id: Variables!): String! }"
        let document = "query Viewer($id: Variables!) { value(id: $id) }"
        await expectCodegenError(containing: ["Variables", "Operation variable: id", "Qualify the scalar mapping"]) {
            try await CodegenFixture.generate(document: document, schema: schema) {
                $0.output.schema.scalars.scalarMapping["Variables"] = .scalar(typeName: "Variables")
            }
        }
        await expectCodegenError(containing: ["Variables", "Operation variable: id", "shadows a type referenced"]) {
            try await CodegenFixture.generate(document: document, schema: schema) {
                $0.output.schema.importedModules = ["Models"]
                $0.output.schema.scalars.scalarMapping["Variables"] = .scalar(typeName: "Models.Variables")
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
