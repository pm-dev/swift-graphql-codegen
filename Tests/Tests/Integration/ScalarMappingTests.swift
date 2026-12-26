import GraphQLCodegen
import Testing

struct ScalarMappingTests {
    @Test
    func qualifiesTypesShadowedByAliasesInDecodersAndProjections() async throws {
        let output = try await CodegenFixture.generate(
            document: """
            query Viewer($show: Boolean!) {
              hero { __typename String: name ... on Human { height } }
              result { String: __typename DecodingError: __typename ...Details @include(if: $show) }
            }
            fragment Details on Named { name }
            """,
            schema: """
            type Query { hero: Named! result: Result! }
            interface Named { name: String! }
            type Human implements Named { name: String! height: Float! }
            type Droid implements Named { name: String! }
            type Post { title: String! }
            union Result = Human | Post
            """,
        ) {
            $0.output.documents.operations.responseData.conformances = ["Codable", "Sendable"]
            $0.output.documents.fragments.conformances = ["Codable", "Sendable"]
        }
        #expect(output.contains("decode(Swift.String.self, forKey: .__typename)"))
        #expect(output.contains("decodeIfPresent(Swift.String.self, forKey: .__matchesNamed)"))
        #expect(output.contains("throw Swift.DecodingError.dataCorrupted(Swift.DecodingError.Context("))
        #expect(output.contains("guard let value else { throw Swift.DecodingError.dataCorrupted("))
        #expect(output.contains("if __hasDetails, __asDetails == nil { throw Swift.DecodingError.dataCorrupted("))
    }

    @Test
    func qualifiesScalarMetatypesShadowedByResponseProperties() async throws {
        let output = try await CodegenFixture.generate(
            document: """
            query Viewer($show: Boolean!) { String: name age ...Details @include(if: $show) }
            fragment Details on Query { name }
            """,
            schema: "type Query { name: String! age: Int! }",
        )
        #expect(output.contains("decode(Swift.String.self, forKey: .String)"))
        #expect(output.contains("decode(Int.self, forKey: .age)"))
    }

    @Test
    func qualifiesOnlyShadowedTypesInResponseModels() async throws {
        let output = try await CodegenFixture.generate(
            document: """
            query Viewer($show: Boolean!) {
              codingKey
              decoder: viewer { id ...Details @include(if: $show) }
            }
            fragment Details on Viewer { name }
            """,
            schema: """
            scalar CodingKey
            type Query { codingKey: CodingKey! viewer: Viewer! }
            type Viewer { id: ID! name: String! }
            """,
        )

        #expect(output.contains("let codingKey: CodingKey"))
        #expect(output.contains("enum CodingKeys: Swift.CodingKey"))
        #expect(output.contains("init(from decoder: Swift.Decoder)"))
        #expect(!output.contains("Swift.String"))
        #expect(!output.contains("Swift.Decodable"))
    }

    @Test
    func qualifiesShadowedPersistedOperationHash() async throws {
        let support = try await CodegenFixture.generate(
            document: "query Viewer { algorithm }",
            schema: "enum SHA256 { STANDARD } type Query { algorithm: SHA256! }",
            outputRelativePath: "Support/Support.swift",
        ) {
            $0.output.support.HTTPSupport?.persistedOperations = .automatic()
        }
        #expect(support.contains("CryptoKit.SHA256.hash("))
    }

    @Test
    func qualifiesShadowedInt() async throws {
        let output = try await CodegenFixture.generate(
            document: "query Viewer { int: viewer { count } count }",
            schema: "type Query { viewer: Query! count: Int! }",
        )
        #expect(output.contains("let count: Swift.Int"))

        let topLevel = try await CodegenFixture.generate(
            document: "query Viewer { ...Int } fragment Int on Query { count }",
            schema: "type Query { count: Int! }",
        )
        #expect(topLevel.contains("count: Swift.Int"))
    }

    @Test
    func qualifiesDefaultScalarTypeShadowedByFragment() async throws {
        let output = try await CodegenFixture.generate(
            document: "query Viewer { ...String } fragment String on Query { label }",
            schema: "scalar Label type Query { label: Label! }",
            outputRelativePath: "SchemaTypes/Schema.swift",
        )
        #expect(output.contains("typealias Label = Swift.String"))
    }

    @Test(arguments: ["String", "Int", "Int32", "Bool", "Double", "Error"])
    func preservesScalarMappingsToFragments(_ typeName: String) async throws {
        let output = try await CodegenFixture.generate(
            document: "query Viewer { payload ...\(typeName) } fragment \(typeName) on Query { message }",
            schema: "scalar Payload type Query { payload: Payload! message: String! }",
            outputRelativePath: "SchemaTypes/Schema.swift",
        ) {
            $0.output.schema.scalars.scalarMapping["Payload"] = .scalar(typeName: typeName)
        }
        #expect(output.contains("typealias Payload = \(typeName)"))
    }

    @Test
    func preservesExplicitlyQualifiedScalarMapping() async throws {
        let output = try await CodegenFixture.generate(
            document: "query Viewer { ...Double } fragment Double on Query { amount }",
            schema: "scalar Amount type Query { amount: Amount! }",
            outputRelativePath: "SchemaTypes/Schema.swift",
        ) {
            $0.output.schema.scalars.scalarMapping["Amount"] = .scalar(typeName: "Swift.Double")
        }
        #expect(output.contains("typealias Amount = Swift.Double"))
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

        let support = try await CodegenFixture.generate(
            document: document,
            schema: schema,
            outputRelativePath: "Support/Support.swift",
            configure: mapScalars,
        )
        #expect(support.contains("case number(Double)"))
        #expect(support.contains("case boolean(Bool)"))

        let unmapped = try await CodegenFixture.generate(document: document, schema: schema)
        #expect(unmapped.contains("let score: Swift.Double"))
        #expect(unmapped.contains("let amount: Double"))
    }

    @Test(arguments: ["Double", "Swift.Double", "Swift::Double"])
    func qualifiesPassThroughScalarsShadowedByNestedTypes(_ spelling: String) async throws {
        let fields = try await CodegenFixture.generate(
            document: "query Viewer { double: viewer { name } score amount }",
            schema: """
            scalar Double
            type Query { viewer: Viewer! score: Float! amount: Double! }
            type Viewer { name: String! }
            """,
        ) {
            $0.output.schema.scalars.scalarMapping["Double"] = .scalar(typeName: spelling)
        }
        let expected = spelling == "Double" ? "Swift.Double" : spelling
        #expect(fields.contains("let score: Swift.Double"))
        #expect(fields.contains("let amount: \(expected)"))
    }

    @Test
    func usesModuleSelectorWhenNestedTypeShadowsSwift() async throws {
        let fields = try await CodegenFixture.generate(
            document: "query Viewer { swift: viewer { name } amount }",
            schema: """
            scalar Double
            type Query { viewer: Viewer! amount: Double! }
            type Viewer { name: String! }
            """,
        ) {
            $0.output.schema.scalars.scalarMapping["Double"] = .scalar(typeName: "Swift.Double")
        }
        #expect(fields.contains("let amount: Swift::Double"))
    }
}
