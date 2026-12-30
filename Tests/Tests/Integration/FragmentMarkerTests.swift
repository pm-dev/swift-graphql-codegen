import CryptoKit
import Foundation
import GraphQLCodegen
import Testing

struct FragmentMarkerTests {
    @Test(arguments: ["...F13", "...F13 @skip(if: true)"])
    func countsGeneratedTypenameTowardFragmentReuse(spread: String) async {
        // Doubling each spread puts the original query just below GraphQL.js's 50,000-unit
        // limit. Inserting __typename in F0 adds 8,191 repeated selections.
        // A statically skipped spread still counts because it remains in the document.
        let fragments = (1 ... 13).map { "fragment F\($0) on Result { ...F\($0 - 1) ...F\($0 - 1) }" }
        await expectCodegenError(containing: ["Maximum fragment reuse exceeded", "Viewer.graphql:1:1"]) {
            try await CodegenFixture.generate(
                document: """
                query Search { result { \(spread) } }
                fragment F0 on Result { ... on User { id name age } }
                \(fragments.joined(separator: "\n"))
                """,
                schema: """
                type Query { result: Result! }
                union Result = User | Post
                type User { id: ID! name: String! age: Int! }
                type Post { id: ID! }
                """,
            )
        }
    }

    @Test
    func omitsMembershipStorageForImpossiblePayloads() async throws {
        let output = try await CodegenFixture.generate(
            document: """
            query Heroes { heroes { ...PilotDetails ... on Human { height } ... on Droid { serial } } }
            fragment PilotDetails on Pilot { name }
            """,
            schema: """
            type Query { heroes: [Character!]! }
            interface Character { id: ID! }
            interface Pilot { name: String! }
            type Human implements Character & Pilot { id: ID! name: String! height: Float! }
            type Droid implements Character { id: ID! serial: String! }
            """,
        )
        #expect(!output.contains("var name: String? {"))
        for type in ["Human", "Droid", "Other"] {
            let declaration = try #require(output.range(of: "struct \(type):"))
            let fields = output[declaration.upperBound...].prefix { $0 != "}" }
            #expect(fields.contains("let __matchesPilot: String?") == (type != "Droid"))
        }
    }

    @Test
    func distinguishesTypeSuffixFromFragmentScope() async throws {
        let output = try await CodegenFixture.generate(
            document: """
            query Search { result { ...Special ...Details } }
            fragment Special on Named_Details { label }
            fragment Details on Result { ...Label }
            fragment Label on Named { name }
            """,
            schema: """
            interface Named { name: String! }
            interface Named_Details { label: String! }
            type User implements Named { name: String! }
            type Post implements Named_Details { label: String! }
            union Result = User | Post
            type Query { result: Result! }
            """,
        )
        #expect(output.contains("container.contains(.__matchesNamed_Details)"))
        #expect(output.contains("container.contains(.__matchesNamed_Details_2)"))
    }

    @Test(arguments: [true, false])
    func manifestMatchesRewrittenOperation(minified: Bool) async throws {
        let fixture = try CodegenFixture(
            schema: """
            interface Named { name: String! }
            type User implements Named { name: String! }
            type Post { title: String! }
            union Result = User | Post
            type Query { result: Result! user: User! }
            """,
            documents: [
                "Search.graphql": """
                query Search {
                  result { __matchesNamed: __typename # 🌙
                    ...Label }
                  overlap: result { __typename ...Kind }
                }
                query Viewer { user { ...Label } }
                """,
                "Label.graphql": "fragment Label on Named { name }",
                "Kind.graphql": "fragment Kind on Named { __typename }",
            ],
        )
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        var configuration = fixture.configuration
        configuration.output.documents.operations.minifyDocument = minified
        let url = fixture.directory.appending(path: "manifest.json")
        try await Codegen(configuration).generatePersistedOperationManifestFile(at: url)
        let manifest = try JSONDecoder().decode(PersistedOperationManifest.self, from: Data(contentsOf: url))
        let search = try #require(manifest.operations.first { $0.name == "Search" })
        let viewer = try #require(manifest.operations.first { $0.name == "Viewer" })
        #expect(!viewer.body.contains("__matches"))
        #expect(search.body.contains(minified ? "__matchesNamed_2:__typename" : "__matchesNamed_2: __typename"))
        #expect(search.body.contains("🌙") == !minified)
        #expect(search.id == SHA256.hash(data: Data(search.body.utf8)).map { String(format: "%02x", $0) }.joined())

        let document = search.body.replacingOccurrences(of: "\n", with: "\n    ")
        let sourceURL = fixture.operationsDirectory.appending(path: "Search.graphql.swift")
        for mode in [Configuration.Output.Documents.FragmentMode.masked, .unmasked, .mergedOnly] {
            configuration.output.documents.fragmentMode = mode
            try await Codegen(configuration).run()
            let source = try String(contentsOf: sourceURL, encoding: .utf8)
            #expect(source.contains(document))
            #expect(source.contains("container.contains(.__matchesNamed_2)"))
            #expect(source.contains("func fragment(_: Label.Key)") == (mode != .mergedOnly))
        }
    }
}
