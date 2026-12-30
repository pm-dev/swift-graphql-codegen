import GraphQLCodegen
import Testing

struct SwiftOutputValidationTests {
    @Test(arguments: ["__typename: name", "... @skip(if: true) { __typename: name }"])
    func rejectsAliasesImpersonatingTypename(selection: String) async {
        await expectCodegenError(containing: "reserved for the __typename field") {
            try await CodegenFixture.generate(
                document: "query Viewer { \(selection) }",
                schema: "type Query { name: String! }",
            )
        }
    }

    @Test
    func exposesPublicFragmentKeysAndMethods() async throws {
        let output = try await CodegenFixture.generate(
            document: """
            query Viewer { ...details }
            fragment details on Query { value }
            """,
            schema: "type Query { value: Int }",
            configure: {
                $0.output.documents.accessLevel = .public
                $0.output.support.accessLevel = .public
            },
        )
        #expect(output.contains("public enum Key { case details }"))
        #expect(output.contains("public func fragment(_: Details.Key) -> Details"))
    }

    @Test
    func acceptsFragmentNamedTypenameAlongsideTypenameField() async throws {
        let output = try await CodegenFixture.generate(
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
            """,
        )

        #expect(output.contains("let __typename: String"))
        #expect(output.contains("func fragment(_: Typename.Key) -> Typename?"))
        #expect(output.contains("func fragment(_: Typename.Key) -> Typename {"))
        #expect(output.contains("return value.fragment(.typename)"))
    }

    @Test
    func rejectsAliasesThatProduceConflictingNestedTypeNames() async {
        await expectCodegenError(containing: "conflicting Swift nested type names") {
            try await CodegenFixture.generate(
                document: """
                query Viewer {
                  viewer: viewer(id: "1") { name }
                  Viewer: viewer(id: "2") { name }
                }
                """,
                schema: """
                type Query { viewer(id: ID!): Viewer! }
                type Viewer { name: String! }
                """,
            )
        }
    }

    @Test
    func exposesAliasForFragmentShadowedByEnclosingType() async throws {
        let output = try await CodegenFixture.generate(
            document: """
            query Viewer {
              avatar: viewer { friend { ...Avatar } }
            }
            fragment Avatar on Viewer { name }
            """,
            schema: """
            type Query { viewer: Viewer! }
            type Viewer { name: String! friend: Viewer! }
            """,
        ) { configuration in
            configuration.output.documents.accessLevel = .public
            configuration.output.support.accessLevel = .public
        }
        #expect(output.contains("public typealias __AvatarFragment = Avatar"))
        #expect(output.contains("func fragment(_: __AvatarFragment.Key) -> __AvatarFragment"))
    }

    @Test(arguments: ["codingKeys: viewer { name }", "CodingKeys: __typename"])
    func rejectsResponseKeyThatConflictsWithCodingKeys(selection: String) async {
        await expectCodegenError(containing: "conflicts with a generated Swift type name") {
            try await CodegenFixture.generate(
                document: """
                query Viewer {
                  \(selection)
                }
                """,
                schema: """
                type Query { viewer: Viewer! }
                type Viewer { name: String! }
                """,
            )
        }
    }

    @Test
    func rejectsSchemaTypesShadowedByFixedOperationTypes() async {
        let collisions = [
            (
                document: "query Viewer { data }",
                schema: """
                enum Data { VALUE }
                type Query { data: Data! }
                """,
            ),
            (
                document: "query Viewer($variables: Variables!) { value(variables: $variables) }",
                schema: """
                input Variables { value: String! }
                type Query { value(variables: Variables!): String! }
                """,
            ),
        ]

        for collision in collisions {
            await expectCodegenError(containing: "shadows a type referenced by generated code") {
                try await CodegenFixture.generate(document: collision.document, schema: collision.schema)
            }
        }
    }

    @Test(arguments: ["Swift.", "Swift::"])
    func preservesCallerControlledConformances(_ prefix: String) async throws {
        let output = try await CodegenFixture.generate(
            document: """
            query Viewer {
              sendable: viewer { name }
            }
            """,
            schema: """
            type Query { viewer: Viewer! }
            type Viewer { name: String! }
            """,
        ) {
            $0.output.documents.modelConformances = [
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
            configuration.output.documents.modelConformances = ["Codable", "Sendable"]
        }

        try await CodegenFixture.generate(document: "query Viewer { values }", schema: schema, configure: configure)
        let source = try await CodegenFixture.generate(
            document: "query Viewer { ...Details } fragment Details on Query { name }",
            schema: schema,
            configure: configure,
        )
        #expect(source.contains("func fragment(_: Details.Key) -> Details"))
    }

    @Test
    func rejectsConflictingTopLevelTypeNames() async {
        await expectCodegenError(containing: "conflicting top-level Swift type names") {
            try await CodegenFixture.generate(
                document: """
                query Viewer { value }
                """,
                schema: """
                enum ViewerQuery { VALUE }
                type Query { value: ViewerQuery! }
                """,
            )
        }
    }

    @Test
    func rejectsCodingKeysWhenSynthesizingInputCoding() async throws {
        let schema = "input Filter { CodingKeys: String } type Query { value(filter: Filter): String }"
        let document = "query Viewer($filter: Filter) { value(filter: $filter) }"
        await expectCodegenError(containing: ["Filter.CodingKeys", "synthesized CodingKeys"]) {
            try await CodegenFixture.generate(document: document, schema: schema)
        }
        try await CodegenFixture.generate(
            document: document,
            schema: "input Filter @oneOf { CodingKeys: String } type Query { value(filter: Filter): String }",
        )
    }

    @Test
    func rejectsVariableNamedCodingKeys() async {
        await expectCodegenError(containing: ["$CodingKeys", "Viewer.graphql", "synthesized CodingKeys"]) {
            try await CodegenFixture.generate(
                document: "query Viewer($CodingKeys: String) { value(input: $CodingKeys) }",
                schema: "type Query { value(input: String): String }",
            )
        }
    }

    @Test
    func rejectsVariableThatDuplicatesExtensionsParameter() async throws {
        let schema = "type Query { value(extensions: String!): String! }"
        await expectCodegenError(containing: ["$extensions", "Viewer.graphql", "initializer"]) {
            try await CodegenFixture.generate(
                document: "query Viewer($extensions: String!) { value(extensions: $extensions) }",
                schema: schema,
            )
        }
        try await CodegenFixture.generate(
            document: "query Viewer($input: String!) { value(extensions: $input) }",
            schema: schema,
        )
    }

    @Test(arguments: ["_", "_3D_MODEL"])
    func rejectsInvalidConvertedCases(value: String) async {
        await expectCodegenError(containing: ["Status.\(value)", "invalid Swift enum case"]) {
            try await CodegenFixture.generate(
                document: "query Viewer { status }",
                schema: "enum Status { \(value) } type Query { status: Status! }",
            ) {
                $0.output.schema.enums.caseConversion = .conversion(from: .macro, to: .lowerCamel)
            }
        }
    }

    @Test
    func rejectsOnlyReferencedEnumsEmptiedByFiltering() async throws {
        let schema = "enum Status { LEGACY @deprecated } type Query { status: Status! name: String! }"
        await expectCodegenError(containing: "Enum 'Status' has no cases") {
            try await CodegenFixture.generate(document: "query Viewer { status }", schema: schema) {
                $0.input.deprecationPolicy = .exclude
            }
        }
        try await CodegenFixture.generate(document: "query Viewer { name }", schema: schema) {
            $0.input.deprecationPolicy = .exclude
        }
        try await CodegenFixture.generate(document: "query Viewer { status }", schema: schema)
    }

    @Test(arguments: ["Decodable", "Swift::Decodable"])
    func decodableOnlyOneOfOmitsEncodingRequirements(_ conformance: String) async throws {
        let source = try await CodegenFixture.generate(
            document: "query Viewer($filter: Filter) { name(filter: $filter) }",
            schema: "input Filter @oneOf { id: ID } type Query { name(filter: Filter): String }",
            outputRelativePath: "SchemaTypes/Schema.swift",
        ) {
            $0.output.support.HTTPSupport = nil
            $0.output.documents.operations.variables.conformances = []
            $0.output.schema.inputObjects.conformances = [conformance]
        }
        #expect(source.contains("init(from decoder:"))
        #expect(!source.contains("func encode(to"))
    }

    @Test
    func publicInputRemainsConstructibleAfterExcludingItsLastField() async throws {
        let source = try await CodegenFixture.generate(
            document: "query Search($filter: Filter!) { search(filter: $filter) }",
            schema: "input Filter { legacy: String @deprecated } type Query { search(filter: Filter!): String }",
            outputRelativePath: "SchemaTypes/Schema.swift",
        ) {
            $0.input.deprecationPolicy = .exclude
            $0.output.schema.accessLevel = .public
        }
        #expect(source.contains("public struct Filter"))
        #expect(source.contains("public init()"))
    }

    @Test
    func rejectsOneOfEmptiedByDeprecationFiltering() async {
        await expectCodegenError(containing: "@oneOf input 'Filter' has no fields") {
            try await CodegenFixture.generate(
                document: "query Viewer($filter: Filter) { name(filter: $filter) }",
                schema: "input Filter @oneOf { id: ID @deprecated } type Query { name(filter: Filter): String }",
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
            try await CodegenFixture.generate(document: document, schema: schema) {
                $0.output.schema.scalars.scalarMapping["Token"] = .scalar(typeName: "Token", module: .module(name: "Models"))
            }
        }
        let output = try await CodegenFixture.generate(
            document: document,
            schema: schema,
            outputRelativePath: "SchemaTypes/Schema.swift",
        ) {
            $0.output.schema.scalars.scalarMapping["Token"] = .scalar(
                typeName: "Token",
                module: .module(name: "Models", prefix: true),
            )
        }
        #expect(output.contains("typealias Token = Models.Token"))
    }

    @Test
    func publicOperationsRequireOnlyExposedTypesToBePublic() async throws {
        let schema = "type Query { id: ID! name: String! }"
        await expectCodegenError(containing: ["AnyEncodable", "support.accessLevel"]) {
            try await CodegenFixture.generate(document: "query Viewer { name }", schema: schema) {
                $0.output.documents.accessLevel = .public
            }
        }
        await expectCodegenError(containing: ["ID", "schema.accessLevel"]) {
            try await CodegenFixture.generate(document: "query Viewer { id }", schema: schema) {
                $0.output.documents.accessLevel = .public
                $0.output.support.accessLevel = .public
            }
        }
        try await CodegenFixture.generate(document: "query Viewer { name }", schema: schema) {
            $0.output.documents.accessLevel = .public
            $0.output.support.accessLevel = .public
        }
    }

    @Test(arguments: ["String", "String! = \"default\""])
    func publicInputsCannotExposeInternalWrappers(fieldType: String) async {
        await expectCodegenError(containing: ["Filter.value", "support.accessLevel"]) {
            try await CodegenFixture.generate(
                document: "query Viewer($input: Filter) { value(input: $input) }",
                schema: "input Filter { value: \(fieldType) } type Query { value(input: Filter): String }",
            ) {
                $0.output.schema.accessLevel = .public
            }
        }
    }

    @Test
    func publicOneOfRequiresPublicSupportForNullableListElements() async throws {
        let document = "query Viewer($input: Filter) { value(input: $input) }"
        try await CodegenFixture.generate(
            document: document,
            schema: "input Filter @oneOf { value: [String!] } type Query { value(input: Filter): String }",
        ) {
            $0.output.schema.accessLevel = .public
        }
        await expectCodegenError(containing: ["Filter.value", "support.accessLevel"]) {
            try await CodegenFixture.generate(
                document: document,
                schema: "input Filter @oneOf { value: [String] } type Query { value(input: Filter): String }",
            ) {
                $0.output.schema.accessLevel = .public
            }
        }
    }

    @Test
    func rejectsAllCasesOnlyWhenGeneratingAnExplicitProperty() async throws {
        let document = "query Viewer { status }"
        let schema = "enum Status { ALL_CASES OLD @deprecated } type Query { status: Status! }"
        try await CodegenFixture.generate(document: document, schema: schema) {
            $0.output.schema.enums.caseConversion = .conversion(from: .macro, to: .lowerCamel)
        }
        try await CodegenFixture.generate(document: document, schema: schema) {
            $0.input.deprecationPolicy = .exclude
            $0.output.schema.enums.caseConversion = .conversion(from: .macro, to: .lowerCamel)
            $0.output.schema.enums.conformances.append("CaseIterable")
        }
        await expectCodegenError(containing: ["Status.ALL_CASES", "allCases", "Remove CaseIterable"]) {
            try await CodegenFixture.generate(document: document, schema: schema) {
                $0.output.schema.enums.caseConversion = .conversion(from: .macro, to: .lowerCamel)
                $0.output.schema.enums.conformances.append("Swift.CaseIterable")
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
            ],
        ) {
            try await CodegenFixture.generate(
                document: "query Compass { direction }",
                schema: """
                enum Direction {
                  NORTH_WEST
                  NORTH__WEST
                }
                type Query { direction: Direction! }
                """,
            ) {
                $0.output.schema.enums.caseConversion = .conversion(from: .macro, to: .lowerCamel)
            }
        }
    }

    @Test
    func rejectsSchemaTypeNamedAfterGeneratedSupportType() async {
        for typeName in ["GraphQLQuery", "GraphQLSubscription", "GraphQLRequestPayload"] {
            await expectCodegenError(containing: "conflicting top-level Swift type names") {
                try await CodegenFixture.generate(
                    document: """
                    query Viewer { value }
                    """,
                    schema: """
                    scalar \(typeName)
                    type Query { value: \(typeName)! }
                    """,
                ) {
                    $0.output.support.HTTPSupport?.persistedOperations = .automatic()
                }
            }
        }
    }

    @Test
    func acceptsCaseDistinctScalarResponseKeys() async throws {
        try await CodegenFixture.generate(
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
            """,
        )
    }
}
