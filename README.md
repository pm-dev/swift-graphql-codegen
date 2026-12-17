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

Swift GraphQL Codegen generates type-safe Swift models and optional networking helpers from GraphQL schemas and operation documents. No runtime dependency required!

The `main` branch supports the [September 2026 GraphQL specification](https://spec.graphql.org/September2026/), including `@oneOf` input objects,
empty selection sets, executable-document descriptions, schema coordinates, and deprecated directives and input values.

- Operation and response models built from Swift structs with stored properties
- GraphQL enums and `@oneOf` input objects represented as Swift enums
- Typed named fragments and conditional `@include` and `@skip` directives
- Native `Codable` generation and `Sendable` defaults
- No runtime package dependency in client applications

Given this GraphQL operation:

```graphql
query Hero($episode: Episode!) {
  hero(episode: $episode) {
    id
    name
  }
}
```

Codegen produces an operation type with nested variables and response models:

```swift
struct HeroQuery: GraphQLQuery {
    static let operationName: String? = "Hero"

    static let document = #"""
    query Hero($episode: Episode!) {
      hero(episode: $episode) {
        id
        name
      }
    }
    """#

    let variables: Variables
    let extensions: [String: AnyEncodable]?

    struct Variables: Encodable, Sendable {
        let episode: Episode
    }

    struct Data: Decodable, Sendable, Hashable {
        let hero: Hero

        struct Hero: Decodable, Sendable, Hashable {
            let id: ID
            let name: String
        }
    }
}
```

- Response models mirror the shape of the response JSON.
- Values decode directly into stored properties rather than a backing dictionary.
- Every referenced named fragment generates a separate Swift type so you can extend and reuse it across operations.
- Only schema types referenced by an operation are generated.

See [Code generation requirements and limitations](Limitations.md) for valid GraphQL that needs
a different name, selection or Swift configuration before it can be generated.

The [Star Wars example](StarwarsExample) demonstrates the generator. The
[generated Node query](Tests/Fixtures/Generated/Operations/NodeQuery.graphql.swift) shows a complete generated operation.

## Usage

Swift GraphQL Codegen supports three integration options:

1. **Swift API:** Configure and run `Codegen` directly. [Example](StarwarsExample/README.md#swift-api-client).
2. **SwiftPM build-tool plugin:** Generate Swift sources automatically during package builds. [Example](StarwarsExample/README.md#build-tool-plugin-client).
3. **Standalone CLI:** Generate Swift sources manually or from a script. [Example](StarwarsExample/README.md#standalone-cli-client).

### 1. Swift API

This example pins `1.0.0-beta.2`. The September 2026 features described above require a newer revision on `main`.

Add `GraphQLCodegen` as a dependency of an executable target:

```swift
// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "MyCodegenCLI",
    platforms: [
        .macOS(.v26),
    ],
    products: [
        .executable(name: "my-codegen-cli", targets: ["MyCodegenCLI"]),
    ],
    dependencies: [
        .package(url: "https://github.com/pm-dev/swift-graphql-codegen", exact: "1.0.0-beta.2"),
    ],
    targets: [
        .executableTarget(
            name: "MyCodegenCLI",
            dependencies: [
                .product(name: "GraphQLCodegen", package: "swift-graphql-codegen"),
            ]
        ),
    ]
)
```

Configure the executable with a schema, GraphQL operation directory, and generated output directory:

```swift
import Foundation
import GraphQLCodegen

@main
struct MyCodegenCLI {
    private static let sourceDirectory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()

    static func main() async throws {
        let generatedDirectory = sourceDirectory.appending(path: "Generated", directoryHint: .isDirectory)

        try await Codegen(
            .configuration(
                input: .input(
                    schemaSource: .SDLSchemaFile(
                        sourceDirectory.appending(path: "schema.sdl", directoryHint: .notDirectory)
                    ),
                    documentDirectories: [
                        sourceDirectory.appending(path: "Operations", directoryHint: .isDirectory),
                    ]
                ),
                output: .output(
                    schema: .schema(directory: generatedDirectory),
                    support: .support(directory: generatedDirectory)
                )
            )
        ).run()
    }
}
```

Run the generator from the package directory:

```bash
swift run my-codegen-cli
```

### 2. SwiftPM Build-Tool Plugin

Add `GraphQLCodegenPlugin` to the Swift package target containing your GraphQL operations:

```swift
.target(
    name: "MyAPI",
    plugins: [
        .plugin(
            name: "GraphQLCodegenPlugin",
            package: "swift-graphql-codegen"
        ),
    ]
)
```

Add `graphql-codegen.json` to the target's directory, such as `Sources/MyAPI/graphql-codegen.json`:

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

Paths are relative to `graphql-codegen.json`. See [schema sources for the plugin](Limitations.md#schema-sources).

### 3. Standalone CLI

The `graphql-codegen` executable accepts the same `graphql-codegen.json` configuration shown above:

```bash
swift run graphql-codegen --file-configuration /path/to/graphql-codegen.json --output-directory /path/to/generated
```

If the schema generates an enum named `Bool`, GraphQL `Boolean` fields use `Swift.Bool`.
Likewise, `Float` fields use `Swift.Double` when a generated type is named `Double`, and
HTTP requests use `Foundation.URL` when the schema generates a `URL` type.

If you explicitly map a scalar to a Swift type of the same name, codegen uses that type
directly. For example, mapping `Double` to `.scalar(typeName: "Double")` lets both `Double`
and `Float` fields use Swift’s `Double` without generating a typealias. Mappings that import
Foundation or another external module keep their typealiases.

Instead of using `--output-directory`, you can configure separate output locations for schema, support, and operation files.
The standalone CLI also supports remote introspection endpoints and custom request headers.
See [schema source requirements](Limitations.md#schema-sources).

By default, codegen warns when an operation uses a deprecated directive or argument. Swift warns when you use a
deprecated property, enum case, or `@oneOf` case. If you request `CaseIterable` for schema enums, `allCases` includes
deprecated cases in declaration order. See [excluding deprecated values](Limitations.md#every-enum-value-is-deprecated).

### Reusing named fragments

Suppose `Result` is a union of `User` and `Post`. Only `User` implements `Named`, which declares
`name: String!`.

```graphql
query Search { result { ...Label } }
fragment Label on Named { name }
```

The generated result exposes `__Label: Label?`. Access the name through `result.__Label?.name`
and extend `Label` once for every operation that uses it.

```swift
import SwiftUI

extension Label {
    func view() -> some View { Text(name) }
}
```

When the client cannot determine whether an interface or union condition matches, codegen
automatically adds an aliased `__typename` inside an inline fragment at the spread site.
If the server adds an `Employee` to `Result` that implements `Named`, the marker lets existing
generated code decode its label. A `Post` still gets `nil`, even if another selection returns
a field called `name`. The marker stays private to the decoder.

When upgrading, replace direct access to previously flattened fields with access through
the fragment property. Regenerate Swift and persisted operation manifests together because
the added selections change operation text and IDs.

### Conditional selections

When selections of the same object merge, fields contributed only by a conditional branch
can be absent. Fields selected on every path remain required when the schema requires them.
See [fragment requirements](Limitations.md#fragments-that-depend-on-a-concrete-type) for when to select `__typename`.

The generated HTTP decoder applies operation defaults for `@include` and `@skip`.
If a custom decoder handles a variable-dependent fragment, pass the operation's
`responseDecodingContext` in `decoder.userInfo[.graphQLResponseDecodingContext]`.

## Configuration

[Configuration](Sources/GraphQLCodegen/Configuration/Configuration.swift) supports:

- Schema sources: SDL files, introspection JSON files, or remote introspection endpoints with custom request headers.
- GraphQL document directories and whether to include or exclude deprecated schema members.
- Separate output locations for generated schema types, operations and fragments, and shared support code.
- Generated file indentation, headers, imported modules, and access levels.
- Custom scalar mappings, including imported modules and optional module-qualified type names.
- Choose Swift `Int` (default) or `Int32` for GraphQL’s `Int` scalar.
- Enum protocol conformances and case conversion.
- Input object property mutability and protocol conformances.
- Operation document minification, extension and variable property mutability, and protocol conformances.
- Variable, response, and named fragment model property mutability and protocol conformances.
- Explicit memberwise initializers for generated document types.
- Optional `URLSession` networking, GET queries, and server-sent event (SSE) subscriptions.
- [Automatic persisted queries](https://the-guild.dev/graphql/yoga-server/docs/features/automatic-persisted-queries) or
  [registered operations](https://the-guild.dev/graphql/yoga-server/docs/features/persisted-operations), with optional support for
  unregistered operations.

### Document output ownership

Every document directory must be readable. Generation stops if discovery fails. A successful run
removes obsolete `.graphql.swift` files recursively from the document output directory, or from
the document directories when generating beside definitions. Reserve that suffix for this generator.
See [document naming requirements](Limitations.md#document-filenames) for shared output directories.

## Contributing

Contributions, documentation improvements, bug reports, and feature requests are welcome through pull requests and GitHub issues.

## Requirements

- Swift 6.4
- macOS 26 or later to run the generator
- iOS 15, macOS 12, tvOS 15, watchOS 8, or visionOS 1 or later for generated HTTP support
- macOS 26, iOS 26, tvOS 26, watchOS 26, or visionOS 26 or later for generated subscription support
