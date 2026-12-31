<p align="center">
  <a href="LICENSE">
    <img src="https://img.shields.io/badge/license-MIT-lightgrey.svg?maxAge=2592000" alt="MIT license">
  </a>
  <a href="https://github.com/apple/swift">
    <img src="https://img.shields.io/badge/Swift-6.4-orange.svg" alt="Swift 6.4 supported">
  </a>
  <a href="https://swift.org/package-manager/">
    <img src="https://img.shields.io/badge/Swift_Package_Manager-compatible-orange?style=flat-square" alt="Swift Package Manager compatible">
  </a>
  <a href="#requirements">
    <img src="https://img.shields.io/badge/generator-macOS%2026%2B-333333.svg" alt="Generator host: macOS 26 or newer" />
  </a>
</p>

# Swift GraphQL Codegen

Swift GraphQL Codegen turns a GraphQL schema and your operations into Swift types.
The generated code has no runtime package dependency. It includes a `URLSession` client by default.

This query uses the [Star Wars schema](StarwarsExample/server/src/schema.graphql).

```graphql
query Hero($episode: Episode!) {
  hero(episode: $episode) {
    id
    name
  }
}
```

The generated `HeroQuery` has an `Episode` parameter and a nested `Data` model.
With the default settings, `fetchHero()` prints the ID and name of R2-D2.

```swift
import Foundation

func fetchHero() async throws {
    let endpoint = URL(string: "https://swift-graphql-codegen-starwars.petermeyers.workers.dev/graphql")!
    let query = HeroQuery(episode: .NEW_HOPE)
    let request = try GraphQLRequest(operation: query, endpoint: endpoint)
    let result = try await URLSession.shared.request(request)

    if let hero = result.data?.hero {
        print(hero.id, hero.name)
    }
    for error in result.errors ?? [] {
        print(error.message)
    }
}
```

The [Star Wars clients](StarwarsExample) enable GET queries and convert enum cases to lower camel case,
so they use `try GraphQLRequest(query: query, endpoint: endpoint)` and `.newHope`.
They also demonstrate fragments, mutations and subscriptions.
See the [generated Node query](Tests/Fixtures/Generated/Operations/NodeQuery.graphql.swift) for a complete operation.

## Requirements

- Swift 6.4 and macOS 26 or later to run the generator
- iOS 15, macOS 12, tvOS 15, watchOS 8, or visionOS 1 or later for generated HTTP support
- Version 26 or later of those platforms for generated subscription support

Codegen supports the [September 2026 GraphQL specification](https://spec.graphql.org/September2026/),
including `@oneOf` input objects, empty selection sets, executable-document descriptions,
schema coordinates and deprecated directives and input values.

## Installation and generation

Choose one integration. All three examples use a Swift 6.4 package with a `MyAPI` target.
Save the schema as `Sources/MyAPI/schema.graphqls`, the query as `Sources/MyAPI/GraphQL/Hero.graphql`
and the Swift function as `Sources/MyAPI/Hero.swift`.

| Integration | When to use it | Example |
| --- | --- | --- |
| [SwiftPM plugin](#swiftpm-plugin) | Generate sources during each build as needed. | [Plugin client](StarwarsExample/README.md#build-tool-plugin-client) |
| [Standalone CLI](#standalone-cli) | Run generation from a script or CI. | [CLI client](StarwarsExample/README.md#standalone-cli-client) |
| [Swift API](#swift-api) | Configure generation in Swift or export a persisted operation manifest. | [Swift API client](StarwarsExample/README.md#swift-api-client) |

For the plugin or Swift API, add this dependency to your package’s `dependencies` array.

```swift
.package(url: "https://github.com/pm-dev/swift-graphql-codegen", from: "1.0.0")
```

### SwiftPM plugin

Attach the build-tool plugin to the target that uses the generated types.

```swift
.target(
    name: "MyAPI",
    plugins: [
        .plugin(name: "GraphQLCodegenPlugin", package: "swift-graphql-codegen"),
    ]
)
```

Create `Sources/MyAPI/graphql-codegen.json`. Paths are relative to this file.

```json
{
  "input": {
    "schemaSource": "schema.graphqls",
    "documentDirectories": ["GraphQL"]
  },
  "output": {
    "schema": {},
    "support": {}
  }
}
```

Build the target. SwiftPM compiles the generated files from the plugin’s work directory.
The plugin requires a local schema and chooses the output directories.

### Standalone CLI

Use the same JSON file with a checkout of `swift-graphql-codegen`. From your client package root,
point `--package-path` at that checkout.

```sh
swift run --package-path /path/to/swift-graphql-codegen graphql-codegen \
  --file-configuration "$PWD/Sources/MyAPI/graphql-codegen.json" \
  --output-directory "$PWD/Sources/MyAPI/Generated"
```

To choose separate destinations, omit `--output-directory` and set `output.schema.directory`
and `output.support.directory` in the JSON file. Operation files go beside their definitions
unless you also set `output.documents.directory`.

### Swift API

Add a separate executable target to the package alongside `MyAPI`. Set the package’s macOS
deployment target to `.macOS(.v26)`. Only the executable needs the generator library.

```swift
.executableTarget(
    name: "GenerateAPI",
    dependencies: [
        .product(name: "GraphQLCodegen", package: "swift-graphql-codegen"),
    ]
)
```

In `Sources/GenerateAPI/GenerateAPI.swift`, direct all three outputs to the client target.

```swift
import Foundation
import GraphQLCodegen

@main
struct GenerateAPI {
    static func main() async throws {
        let client = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "MyAPI", directoryHint: .isDirectory)
        let generated = client.appending(path: "Generated", directoryHint: .isDirectory)
        let codegen = Codegen(
            .configuration(
                input: .input(
                    schemaSource: .SDLSchemaFile(client.appending(path: "schema.graphqls")),
                    documentDirectories: [client.appending(path: "GraphQL", directoryHint: .isDirectory)]
                ),
                output: .output(
                    schema: .schema(directory: generated),
                    documents: .documents(directory: .directory(generated)),
                    support: .support(directory: generated)
                )
            )
        )
        try await codegen.run()
    }
}
```

Run `swift run GenerateAPI` from the package root before building `MyAPI`.

### Generated files

Codegen writes `Schema.swift`, `Support.swift` and one `.graphql.swift` file per document.
Only schema types used by your operations are generated.

**Reserve the `.graphql.swift` suffix for codegen.** A successful run recursively removes obsolete
files with that suffix from the document output directory, or from the input directories when
generating beside definitions. See [document filenames](docs/Limitations.md#document-filenames).

## Using generated operations

- Construct operations and input objects with their initializers. For nullable inputs, `nil` omits
  the variable or field and `.null` sends an explicit null. List elements cannot be omitted.
  For example, `[Int]!` accepts `[GraphQLNullable<Int>]` such as `[.value(5), .null]`.
- Decode immutable response models from JSON. GraphQL enum results use `GraphQLEnum` so clients
  can handle unknown values. When a selection distinguishes concrete types on an interface or union,
  switch over those types and use `.other` for the rest.
- Read fields selected by a named fragment through `fragment(_:)` by default.
  See [fragments and conditional selections](docs/Selections.md) for masking, `@include`, `@skip`
  and [restoring saved data](docs/Selections.md#restoring-saved-response-data).

## Configuration

The [Swift configuration](Sources/GraphQLCodegen/Configuration) and
[JSON options](Sources/graphql-codegen/ExecutableConfigurationFile.swift) control generation.

- [Schema sources](docs/Limitations.md#schema-sources) include SDL, introspection JSON and,
  with the CLI or Swift API, remote introspection endpoints with custom headers.
- [Schema types](docs/Limitations.md#swift-types) support custom scalar mappings, `Int` or `Int32`
  for GraphQL integers, enum case conversion and mutable or immutable input objects.
- [HTTP support](docs/HTTP.md) includes request customization, GET queries, persisted operations
  and subscriptions over server-sent events. You can also use your own transport.
- [Generation requirements and limitations](docs/Limitations.md) explain naming conflicts,
  access levels and protocol conformances.

## Contributing

Bug reports, feature requests and pull requests are welcome.
Run [`Scripts/check-http-clients`](Scripts/check-http-clients) from the repository root to
generate clients for 128 HTTP configurations. The script uses Python 3 and Swift to compile
each distinct client and check requests from a separate module.
