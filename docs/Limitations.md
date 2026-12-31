# Code generation requirements and limitations

Valid GraphQL can produce invalid Swift. Codegen checks the declarations it plans to write.
The Swift compiler still checks your custom types and imports.

- [Operations and fragments](#operations-and-fragments)
- [Swift types](#swift-types)
- [Access levels and HTTP support](#access-levels-and-http-support)
- [Files and schema sources](#files-and-schema-sources)

## Operations and fragments

### A variable named `$extensions`

Every operation initializer reserves `extensions` for request metadata, even with HTTP support disabled.
Rename `$extensions` to `$input` and update callers. Keep the server argument named `extensions`.

```graphql
query Viewer($input: String!) {
  value(extensions: $input)
}
```

### Schema introspection

Generated client operations support `__typename`. You can alias it as `kind: __typename`,
but the response key `__typename` is reserved. To inspect the schema, use an introspection
endpoint or a saved introspection response as the schema source. Codegen rejects `__schema` and
`__type` in client operations.

### Fragment type conditions

When a selection set distinguishes concrete types, codegen requests an unaliased `__typename`
inside that selection set. Skipping an enclosing fragment can still omit the field.

For inline and named fragments that depend on interface or union membership, codegen adds aliases
such as `__matchesNamed: __typename`. The server returns the alias when the type matches, including
for types added after code generation. A matching type alone does not mean the fragment was selected.
Its `@include` and `@skip` directives still apply.

These markers also let the decoder identify selected fields in `mergedOnly` mode. Changing
[fragment mode](Selections.md#named-and-inline-fragments) preserves the operation document and
its persisted identifier.

Upgrading codegen can change persisted identifiers even when your GraphQL files stay the same.
Codegen now omits injected `__typename` fields inside statically skipped selections. It also
chooses type markers before expanding named fragments, so it can keep a marker even when a
fragment already supplies `__typename`. If you use [registered operations](../README.md#when-to-hash-operation-documents),
regenerate the manifest and publish any changed identifiers before deploying the updated client.

### Duplicate fragment names

Define each fragment once across all files. Other operations can spread the same definition.

## Swift types

### Conflicting type names

| Conflict | Fix |
| --- | --- |
| `query Viewer` and `fragment ViewerQuery` both generate `ViewerQuery` | Rename either definition. |
| Object aliases `user` and `User` both generate `User` | Change one alias to `profile`. |
| A nested type hides a schema type or generated `CodingKeys` | Change the object alias. |
| An operation variable or ordinary input field named `CodingKeys` prevents Swift from synthesizing encoding or decoding | Rename the variable or schema field. |
| A schema type clashes with `Data`, `Variables` or `GraphQLEnum` in the same scope | Rename the schema type. |

**Built-in scalars.** When a generated type shadows a Swift scalar, codegen qualifies the
scalar reference, such as `Swift.String` or `Swift.Int`. If a type also shadows the module name,
codegen uses a module selector such as `Swift::String`. Use the same qualification in handwritten
code in the same module.

### Invalid or duplicate enum cases

Converting macro case to lower camel case can change which names are valid.

| GraphQL value | Swift case | Fix |
| --- | --- | --- |
| `_3D_MODEL` | `3dModel` starts with a digit | Disable `output.schema.enums.caseConversion` or use `MODEL_3D`. |
| `_` | Empty | Disable conversion to preserve `_` as an escaped Swift case, or rename it. |
| `NEW_HOPE` and `NEW__HOPE` | Both become `newHope` | Use distinct words or disable conversion. |

### Every enum value is deprecated

With `input.deprecationPolicy` set to `exclude`, selecting `status` would leave no cases.
Swift requires at least one case in a raw-value enum.

```graphql
enum Status { LEGACY @deprecated(reason: "Retired") }
type Query { status: Status! }
```

Keep the default `include` policy, add a non-deprecated value, or stop selecting `status`.
Unused enums are skipped. The `exclude` policy also rejects direct use of deprecated members.

### A scalar alias refers to itself

Set `prefix: true` to generate `typealias Token = Models.Token`.
Importing `Models` alone would produce `typealias Token = Token`.

```swift
Configuration.Output.Schema.Scalars.scalars(scalarMapping: [
    "Token": .scalar(typeName: "Token", module: .module(name: "Models", prefix: true)),
])
```

Mapping `Double` to `.scalar(typeName: "Double")` uses Swift's type directly.
Codegen automatically qualifies same-name Foundation mappings such as `Foundation.Date`.

## Access levels and HTTP support

### Public declarations expose internal types

All three output groups default to `internal`. When making an API public, expose its dependencies too.

| If you make this public | Also make public |
| --- | --- |
| Any operation, because `extensions` uses `AnyEncodable` | Support |
| A document using a generated enum, input object or scalar alias such as `ID` | Schema |
| An input using `GraphQLNullable` or `GraphQLHasDefault` | Support |

For `@oneOf`, the selected value is required. A field of type `[String!]` needs no wrapper.
A field of type `[String]` uses `[GraphQLNullable<String>]` because an element can be null.

### Custom HTTP model conformances

The generator checks conformances only for operations it can execute over HTTP.
Subscriptions count only when `subscriptionSupport` is enabled.

- Response data always conforms to `Decodable`. Include `Sendable` in `output.documents.modelConformances` for HTTP.
- If any of these operations declares variables, its variables type needs `Encodable` and `Sendable`.

With HTTP support enabled, `GraphQLQuery` and `GraphQLMutation` always refine
`GraphQLSingleResponseOperation`. Both `GraphQLSingleResponseOperation` and `GraphQLSubscription`
refine `GraphQLOperation`. Adding or removing an operation does not change this hierarchy.
Transport helpers are generated only for the operations the client can execute.

The generated protocols also accept handwritten operations. Supply `operationName` and `variables`
even when every generated operation is anonymous or has no variables. For an anonymous operation,
use `static let operationName: String? = nil`. For an operation without variables, use
`let variables: Never? = nil`. When the protocol requires `operationIdentifier`, supply a static string.

For APQ, use the lowercase hexadecimal SHA-256 digest of the exact UTF-8 document sent on retry,
including fragments and whitespace. For registered operations, use the ID in the server's manifest.
Registered-only handwritten operations can supply the manifest ID without declaring a document.
With runtime hashing, a handwritten operation can use
`static let operationIdentifier = computeOperationIdentifier(for: document)` to hash its `document` once.
With codegen hashing, supply the identifier yourself. Formatting or minification can change the hash.

If you supply your own transport, set `HTTPSupport: nil` to disable these HTTP requirements.

### Encoding responses and named fragments

With `Encodable` enabled, generated models encode merged fields under their GraphQL response
keys, including the server’s type markers. Fragment projections and selection flags
are omitted. A field returned by one selection can be present even when another selection
of that field was skipped.

[Restore saved data](../README.md#restoring-saved-response-data) with the same operation and
variable values. When decoding a fragment separately, supply the original operation’s decoding
context if the fragment depends on directive variables.

## Files and schema sources

### Document filenames

- **Shared output directory** — Filenames must be unique ignoring case. Rename duplicates such as `Users/Details.graphql` and
  `Teams/details.graphql`, or use `.definition` to generate beside each source.
- **Anonymous operations** — Codegen derives the Swift name from the filename.
  For `---.graphql`, name the operation or rename the file to `Viewer.graphql`.

### Schema sources

The SwiftPM build-tool plugin cannot fetch a remote schema. Point `schemaSource` at a checked-in
SDL or introspection JSON file.

Remote endpoints must support September 2026 introspection. For older servers, supply SDL.
When exporting JSON, request `directives(includeDeprecated: true)` with `isDeprecated` and
`deprecationReason` to preserve directive deprecations.
