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

Swift GraphQL Codegen generates type-safe Swift models and optional networking helpers from GraphQL schemas and operation documents.

The generator supports the [September 2026 GraphQL specification](https://spec.graphql.org/September2026/), including `@oneOf` input objects,
empty selection sets, executable-document descriptions, schema coordinates, and deprecated directives and input values.

- Response models that use Swift structs and enums to represent the fields you select
- Exhaustive switching over concrete types selected on interfaces and unions
- GraphQL enums and `@oneOf` input objects represented as Swift enums
- Reusable [named fragments](#named-and-inline-fragments) with read-only projections
- Conditional selections with `@include` and `@skip`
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

    struct Data: Codable, Sendable, Hashable {
        let hero: Hero

        struct Hero: Codable, Sendable, Hashable {
            let id: ID
            let name: String
        }
    }
}
```

- Construct operations and inputs with their initializers. Decode response models from JSON.
- Operations, variables, response models, and named fragments are immutable. Each response key is stored once per object.
- For nullable inputs, `nil` omits a variable or input field and `.null` sends an explicit null.
  List positions cannot be omitted. For example, `[Int]!` accepts `[GraphQLNullable<Int>]`, such as `[.value(5), .null]`.
- By default, each named fragment an operation can select generates a reusable Swift type.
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

Add `GraphQLCodegen` as a dependency of an executable target. The package example pins
`1.0.0-beta.4`. See the [README for that release](https://github.com/pm-dev/swift-graphql-codegen/blob/1.0.0-beta.4/README.md)
for its API. The response model and fragment examples below describe the code on this branch.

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
        .package(url: "https://github.com/pm-dev/swift-graphql-codegen", exact: "1.0.0-beta.4"),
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

### Named and inline fragments

Each response key has one stored value, even when several fragments select it.
Call `hero.fragment(.details)` to project the named spread `...details` from those values.
The generated keys let code completion suggest the fragments available on `hero`.

```graphql
query Hero {
  hero {
    ...details
    ... on Human { height }
    ... on Droid { primaryFunction }
  }
}
fragment details on Character { id name }
```

```swift
let details = hero.fragment(.details)
print(details.id, details.name)
switch hero {
case .human(let human): print(human.height)
case .droid(let droid): print(droid.primaryFunction)
case .other(let other): print(other.__typename)
}
```

A directive on `hero` can make `hero` optional. Once you have a hero, an unconditional
`...details` spread still returns `Details` directly. The projection is optional when
directives or type conditions can exclude the fragment while the object is present.
If several paths spread the same fragment, the projection returns `nil` only when none match.
Projecting a list of objects can visit every element. Save the result in a local
constant when you use it more than once.

Use `output.documents.fragmentMode` to choose how Swift exposes named fragments.
For the query above, all three modes send the same GraphQL document and use the same
persisted operation identifier.

| Mode | Read the name with | Generates a reusable `Details` type |
| --- | --- | --- |
| `masked` (default) | `hero.fragment(.details).name` | Yes |
| `unmasked` | `hero.name` or `hero.fragment(.details).name` | Yes |
| `mergedOnly` | `hero.name` | No |

If you use fragments only to organize GraphQL documents, choose
`.documents(fragmentMode: .mergedOnly)` in Swift or set `"fragmentMode": "mergedOnly"`
under `output.documents` in JSON. This omits the fragment types, `fragment(_:)` methods
and any selection flags used solely by those methods.

If you previously set `fragmentMasking: false`, use `fragmentMode: .unmasked` in Swift or
`"fragmentMode": "unmasked"` in JSON. Omit the option to keep the default masking behavior.

Masking hides fields but keeps nested fragment projections available on the same object.
For example, if `details` also spreads `...identity` on the hero, you can call either
`hero.fragment(.identity)` or `details.fragment(.identity)`.

Inline fragments always expose their fields directly. Read `height` on the Human payload
and `primaryFunction` on the Droid payload. Only concrete types distinguished
by the selection get a case. Other implementations, including future ones, share `.other`.
Selections that never distinguish a concrete type keep a struct.

For nested selections, if all characters select `companion { id }` and an inline fragment
adds `... on Human { companion { name } }`, `hero.companion` exposes just `id`.
The Human payload exposes both `id` and `name` on its companion.

Response models and named fragments have no public memberwise initializers. Decode a sample
response to create a test fixture. To edit a value, copy it into local state and pass the
updated value to a mutation.

### Conditional selections

In all three fragment modes, codegen omits selections marked with `@skip(if: true)` or
`@include(if: false)` from Swift models. This applies to fields, inline fragments and named spreads.

```graphql
query Viewer {
  viewer {
    id
    name @skip(if: true)
    ...Details @include(if: false)
  }
}
fragment Details on Viewer { friends { id } }
```

The Swift model for `viewer` only exposes `id`. Another selection can still request
`name`, and another spread can still use `Details`. If every spread is statically
skipped, codegen omits the Swift fragment type. The GraphQL document still includes
the directives and fragment definition.

Codegen no longer inserts `__typename` inside a statically skipped field. If you use
registered operations, regenerate the manifest and publish any changed operation IDs
before deploying the updated client.

A response key can be present even when a particular selection was skipped. In this query,
either the direct selection or the fragment can request `displayName`.

```graphql
query SharedName($show: Boolean!, $hide: Boolean!) {
  viewer {
    friends {
      id
      displayName: name @skip(if: $hide)
      ...FriendName @include(if: $show)
    }
  }
}

fragment FriendName on Viewer { displayName: name }
```

When both variables are `true`, the direct selection is skipped and the fragment is selected.
In the default `masked` mode, `friend.displayName` is `nil` and the fragment exposes the name.
In `unmasked` and `mergedOnly` modes, `friend.displayName` returns the name whenever either
selection requests it.

See [fragment type conditions](Limitations.md#fragment-type-conditions) for the fields codegen adds to the operation document.

When every selection of a field is skipped at runtime, the decoder assigns `nil` without
reading the response value. Selected nullable fields use `decodeIfPresent`, so missing and null values
both decode as `nil`.

Selected non-null fields use Swift’s standard decoding errors. For a missing field,
`DecodingError.keyNotFound` carries the response key separately from the parent’s coding path.
For an explicit `null`, `DecodingError.valueNotFound` includes the field in the coding path.

When decoding needs an `@include` or `@skip` variable, the generated operation provides a
`responseDecodingContext` with the effective Boolean values, including defaults. In `mergedOnly`
mode, the decoder can ignore variables used solely for fragment projections. The operation
still sends them to the server.
If a required variable is missing from the context, decoding throws `DecodingError.dataCorrupted`
with the variable name and the coding path of the model that needs it.
The default HTTP decoder supplies this context automatically. When decoding the `data` object
yourself, pass the context through `userInfo`. This example uses the default `masked` mode.

```swift
import Foundation

let query = SharedNameQuery(show: true, hide: true)
let json = Foundation.Data(#"{"viewer":{"friends":[{"id":"1","displayName":"Leia"}]}}"#.utf8)
let decoder = Foundation.JSONDecoder()
decoder.userInfo[.graphQLResponseDecodingContext] = query.responseDecodingContext
let responseData = try decoder.decode(SharedNameQuery.Data.self, from: json)
let friend = responseData.viewer.friends[0]
assert(friend.displayName == nil)
assert(friend.fragment(.friendName)?.displayName == "Leia")
```

With `mergedOnly`, use the same decoder and read the merged field directly. The decoder
still needs both variables to decide whether the response must include `displayName`.

```swift
assert(friend.displayName == "Leia")
```

A handwritten operation that reuses this response type must supply its effective directive
values in `responseDecodingContext`. You can also use the manual decoding approach above
for subscriptions when `subscriptionSupport` is disabled.

### Restoring saved response data

For operations with generated HTTP support, `response(from:)` decodes the JSON for the
operation’s `Data` model. To save the model, keep `Encodable` in `output.documents.modelConformances`
(the default). Continuing the [example above](#conditional-selections), encode the decoded
`SharedNameQuery.Data` value and restore it with the same operation and variables.

```swift
let bytes = try Foundation.JSONEncoder().encode(responseData)
let restored = try query.response(from: bytes)
let restoredFriend = restored.viewer.friends[0]
assert(restoredFriend.displayName == nil)
assert(restoredFriend.fragment(.friendName)?.displayName == "Leia")
```

The saved JSON contains `displayName` once. It cannot tell you which selection requested
the field. The operation supplies that information again from its directive variables and
defaults. Each call creates a fresh decoder. To customize it, use a trailing closure such as
`try query.response(from: bytes) { $0.dateDecodingStrategy = .iso8601 }`.

Use `GraphQLRequest<SharedNameQuery>.defaultDecoder` to decode a full GraphQL response
that includes the top-level `data`, `errors` or `extensions` keys.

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
- Operation document minification and protocol conformances for operations and their variables.
- [Named fragment projections and field visibility](#named-and-inline-fragments) via `output.documents.fragmentMode`.
- Shared protocol conformances for responses and named fragments via `output.documents.modelConformances`.
  Both always conform to `Decodable`. The default adds `Encodable`, `Sendable`, and `Hashable`.
  To disable encoding for models that use decode-only custom scalars, pass `["Sendable", "Hashable"]`.
- Optional `URLSession` networking, GET queries, and server-sent event (SSE) subscriptions.
- [Automatic persisted queries](https://the-guild.dev/graphql/yoga-server/docs/features/automatic-persisted-queries) or
  [registered operations](https://the-guild.dev/graphql/yoga-server/docs/features/persisted-operations), with optional support for
  unregistered operations.

### Automatic persisted queries

Generated HTTP requests send the full operation document by default. If your server supports
automatic persisted queries (APQ), you can send a hash first. On a cache miss, the generated
`URLSession` helper retries with the document and hash. APQ applies only to queries and mutations.

In the Swift example above, pass `.automatic()` when configuring the support output.

```swift
support: .support(
    directory: generatedDirectory,
    HTTPSupport: .httpSupport(persistedOperations: .automatic())
)
```

For the build-tool plugin or CLI, set the strategy in `output.support` in `graphql-codegen.json`.

```json
{
  "httpSupport": {
    "persistedOperations": { "strategy": "automatic" }
  }
}
```

### When to hash operation documents

Both `.automatic()` and `.registered()` default to `operationIdentifierGeneration: .runtime`.
Generated operations keep their document and use CryptoKit to compute the SHA-256 identifier
once, on first access. This avoids conflicts on a generated hash line when teammates edit
different parts of the same operation and commit generated Swift.

Choose `.codegen` to embed the identifier during generation. The client then needs no CryptoKit
or runtime hashing. This works well when generating Swift during a build. If you commit generated
Swift, regenerate it after merging document changes so the embedded hash stays in sync.

| Strategy | Runtime hashing | Codegen hashing |
| --- | --- | --- |
| Automatic | Retains the document for retries | Retains the document for retries |
| Registered with fallback | Retains the document for fallback | Retains the document for fallback |
| Registered only | Retains the document for hashing | Omits the document |

Registered-only requests always omit the `query` field. Enabling `allowUnregisteredOperations`
is what lets a caller opt into sending the document. For registered operations, regenerate and
publish the manifest whenever the document bytes change, including changes to minification.
Runtime hashing avoids conflicts in generated Swift, but a checked-in manifest can still conflict.

For example, to omit the document from a registered-only client, use
`.registered(operationIdentifierGeneration: .codegen)` or set `output.support.httpSupport.persistedOperations` to

```json
{
  "strategy": "registered",
  "operationIdentifierGeneration": "codegen"
}
```

For APQ, use `.automatic(operationIdentifierGeneration: .codegen)` or set the same JSON option
with `"strategy": "automatic"`. See [handwritten operation requirements](Limitations.md#custom-http-model-conformances).

### Document output ownership

Every document directory must be readable. Generation stops if discovery fails. A successful run
removes obsolete `.graphql.swift` files recursively from the document output directory, or from
the document directories when generating beside definitions. Reserve that suffix for this generator.
See [document naming requirements](Limitations.md#document-filenames) for shared output directories.

## Contributing

Contributions, documentation improvements, bug reports, and feature requests are welcome through pull requests and GitHub issues.

Run [`Scripts/check-http-clients`](Scripts/check-http-clients) from the repository root to
generate clients for 128 HTTP configurations. The script uses Python 3 and Swift to compile
each distinct client and check requests from a separate module.

## Requirements

- Swift 6.4
- macOS 26 or later to run the generator
- iOS 15, macOS 12, tvOS 15, watchOS 8, or visionOS 1 or later for generated HTTP support
- macOS 26, iOS 26, tvOS 26, watchOS 26, or visionOS 26 or later for generated subscription support
