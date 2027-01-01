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

Swift GraphQL Codegen turns your GraphQL schema and operations into type-safe Swift code.

- Native Swift response structs and enums that conform to `Codable`, `Sendable` and `Hashable` by default
- Zero runtime package dependencies
- [HTTP support](docs/HTTP.md) through an extension on `URLSession`
- Reusable Swift types for [named fragments](docs/Selections.md#named-and-inline-fragments)
- Exhaustive `switch` statements for [interfaces and unions](docs/Selections.md#switching-on-concrete-types)

This query asks the [Star Wars API](StarwarsExample/server/src/schema.graphql) for the hero
of a particular episode.

```graphql
query Hero($episode: Episode!) {
  hero(episode: $episode) {
    id
    name
  }
}
```

Here’s the part of the generated `HeroQuery` that defines the variables and response.
The query asks for just `id` and `name`, so those are the only fields on `Hero`.

```swift
struct HeroQuery: GraphQLQuery {
    // …

    struct Variables: Encodable, Sendable {
        let episode: Episode
    }

    struct Data: Codable, Sendable, Hashable {
        let hero: Hero

        struct Hero: Codable, Sendable, Hashable {
            let id: ID
            let name: String
        }
    }
}
```

To run the query, pass an `Episode` directly to `HeroQuery`. When the request succeeds,
`result.data` contains a `HeroQuery.Data` value. Calling `fetchHero()` prints `2001 R2-D2`.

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

The [Star Wars clients](StarwarsExample) also show how to use fragments, mutations and subscriptions.
They enable GET, so queries use the `query:` label. They also convert enum cases to lower
camel case, so `.NEW_HOPE` becomes `.newHope`.

See the [generated Node query](Tests/Fixtures/Generated/Operations/NodeQuery.graphql.swift)
for a complete generated operation.

## Requirements

- **Generator** — Swift 6.4 on macOS 26 or later
- **HTTP client** — iOS 15, macOS 12, tvOS 15, watchOS 8, visionOS 1 or later
- **Subscriptions** — Version 26 or later on each platform

Codegen supports the [September 2026 GraphQL specification](https://spec.graphql.org/September2026/),
including `@oneOf` input objects, empty selection sets, descriptions in executable documents,
schema coordinates and deprecated directives and input values.

## Installation and generation

| Integration | When to use it | Example |
| --- | --- | --- |
| [SwiftPM plugin](#swiftpm-plugin) | You want SwiftPM to regenerate files as you build. | [Plugin client](StarwarsExample/README.md#build-tool-plugin-client) |
| [Standalone CLI](#standalone-cli) | You run codegen from a script or in CI. | [CLI client](StarwarsExample/README.md#standalone-cli-client) |
| [Swift API](#swift-api) | You want to configure codegen in Swift or export a manifest of persisted operations. | [Swift API client](StarwarsExample/README.md#swift-api-client) |

To follow along, start with a Swift 6.4 package that has a target named `MyAPI`.
Save these three files in `Sources/MyAPI/`.

- `schema.graphqls` — the [Star Wars schema](StarwarsExample/server/src/schema.graphql)
- `GraphQL/Hero.graphql` — the `Hero` query above
- `Hero.swift` — the `fetchHero()` function above

If you’re using the plugin or Swift API, add the package to `dependencies` in `Package.swift`.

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

When you build `MyAPI`, SwiftPM compiles the files the plugin generates in its work directory.
The plugin needs a local schema file and chooses the output directories for you.

### Standalone CLI

Save the [plugin configuration](#swiftpm-plugin) in `Sources/MyAPI/graphql-codegen.json`.
Run this command from the root of your client package, replacing `/path/to/swift-graphql-codegen`
with the path to your checkout of the generator.

```sh
swift run --package-path /path/to/swift-graphql-codegen graphql-codegen \
  --file-configuration "$PWD/Sources/MyAPI/graphql-codegen.json" \
  --output-directory "$PWD/Sources/MyAPI/Generated"
```

If you’d like to keep the files in separate directories, omit `--output-directory` and set
`output.schema.directory` and `output.support.directory` in the JSON file. Codegen writes each
operation next to its `.graphql` file unless you set `output.documents.directory`.

### Swift API

Add an executable target alongside `MyAPI` and set the package’s macOS deployment target to
`.macOS(.v26)`. Only the executable needs to depend on `GraphQLCodegen`.

```swift
.executableTarget(
    name: "GenerateAPI",
    dependencies: [
        .product(name: "GraphQLCodegen", package: "swift-graphql-codegen"),
    ]
)
```

Create `Sources/GenerateAPI/GenerateAPI.swift`. This example writes all the generated Swift
files to `Sources/MyAPI/Generated` so they compile as part of `MyAPI`.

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
It includes only the schema types your operations use.

**Reserve `.graphql.swift` for generated files.** Each successful run deletes obsolete
`.graphql.swift` files from the document output directory and its subdirectories. If you
generate files next to your GraphQL documents, the same rule applies to the input directories.
See [document filenames](docs/Limitations.md#document-filenames).

## Using generated operations

- **Nullable inputs** — Pass `nil` to leave out a variable or input field, or `.null` to send
  an explicit null. You can’t leave out a list element. For example, a GraphQL `[Int]!` input
  takes a Swift `[GraphQLNullable<Int>]` value such as `[.value(5), .null]`.
- **Response models** — Decode these immutable values from JSON. For enum fields, `GraphQLEnum`
  lets you handle values the server added after you generated your code.
- **Interfaces and unions** — If you select different fields for different concrete types,
  you can switch over those types in Swift. The `.other` case covers the rest.
- **Fragments** — By default, you read a named fragment’s fields with `fragment(_:)`.
  See [fragments and conditional selections](docs/Selections.md) for examples of `@include`,
  `@skip` and [restoring saved data](docs/Selections.md#restoring-saved-response-data).

## Configuration

You can configure codegen [in Swift](Sources/GraphQLCodegen/Configuration) or
[in JSON](Sources/graphql-codegen/ExecutableConfigurationFile.swift).

- [Choose a schema source](docs/Limitations.md#schema-sources). All three integrations accept
  SDL and introspection JSON files. The CLI and Swift API can also fetch a schema from a remote endpoint.
- [Customize Swift types](docs/Limitations.md#swift-types). Choose `Int` or `Int32` for GraphQL
  integers, convert enum cases to lower camel case or make input objects mutable.
- [Map custom scalars](docs/Limitations.md#custom-scalar-mappings). Generated fields use the
  schema typealias when codegen creates one. Rename conflicting declarations to keep the alias
  visible. For a shadowed standard library scalar, qualify the mapping explicitly, as in `Swift.Double`.
- [Configure the HTTP client](docs/HTTP.md). Add headers, enable GET, use persisted operations,
  stream updates over server-sent events or use your own transport.

If you run into naming conflicts or have questions about access levels or protocol conformances,
see [generation requirements and limitations](docs/Limitations.md).

## Contributing

Bug reports, feature requests and pull requests are welcome.
Run [`Scripts/check-http-clients`](Scripts/check-http-clients) from the repository root to
generate clients for 128 HTTP configurations. The script uses Python 3 and Swift to compile
each distinct client and check requests from a separate module.
