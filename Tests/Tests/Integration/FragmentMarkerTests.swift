import CryptoKit
import Foundation
import GraphQLCodegen
import Testing

struct FragmentMarkerTests {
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
                  result { __gql_0: __typename # 🌙
                    ...Label }
                }
                query Viewer { user { ...Label } }
                """,
                "Label.graphql": "fragment Label on Named { name }",
            ]
        )
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let codegen = Codegen(.configuration(
            input: .input(schemaSource: .SDLSchemaFile(fixture.schemaURL), documentDirectories: [fixture.operationsDirectory]),
            output: .output(
                schema: .schema(directory: fixture.schemaTypesDirectory),
                documents: .documents(operations: .operations(minifyDocument: minified)),
                support: .support(directory: fixture.directory)
            )
        ))
        try await codegen.run()
        let url = fixture.directory.appending(path: "manifest.json")
        try await codegen.generatePersistedOperationManifestFile(at: url)
        let manifest = try JSONDecoder().decode(PersistedOperationManifest.self, from: Data(contentsOf: url))
        let search = try #require(manifest.operations.first { $0.name == "Search" })
        let viewer = try #require(manifest.operations.first { $0.name == "Viewer" })
        #expect(!viewer.body.contains("__gql_"))
        #expect(search.body.contains(minified ? "___gql_0:__typename" : "___gql_0: __typename"))
        #expect(search.body.contains("🌙") == !minified)
        #expect(search.id == SHA256.hash(data: Data(search.body.utf8)).map { String(format: "%02x", $0) }.joined())
        let source = try String(contentsOf: fixture.operationsDirectory.appending(path: "Search.graphql.swift"), encoding: .utf8)
        #expect(source.contains(search.body.replacingOccurrences(of: "\n", with: "\n    ")))
        #expect(source.contains("container.contains(.___gql_0)"))
    }
}
