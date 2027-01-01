# Code generation requirements and limitations

A name that’s valid in GraphQL can conflict with another name in Swift. Codegen checks
the declarations it generates. The Swift compiler checks your custom types and imports.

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

If you select different fields for different concrete types, codegen requests `__typename`
so the decoder can tell the types apart. If you skip the enclosing fragment, the server
can omit `__typename` too.

For a fragment on an interface or union, codegen may add an alias such as
`__matchesNamed: __typename`. The server returns that key when the type matches, even for
types added after you generated the client. The decoder also checks `@include` and `@skip`
to decide whether to include the fragment.

The decoder uses these markers even in `mergedOnly` mode. Changing
[fragment mode](Selections.md#named-and-inline-fragments) leaves the GraphQL document
and its persisted ID unchanged.

For [registered operations](HTTP.md#registered-operations), publish a new manifest whenever
the generated document changes, even if the source `.graphql` file stays the same.

### Duplicate fragment names

Define each fragment in one file. You can reuse it in as many operations as you like.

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

### Deprecated members

By default, codegen keeps deprecated members and warns when your operations use deprecated
directives or arguments. Swift warns when you use a deprecated property, enum case or
`@oneOf` case. If you enable `CaseIterable`, `allCases` includes deprecated cases in declaration order.

If you set `input.deprecationPolicy` to `exclude`, codegen rejects operations that use deprecated
members. In this example, excluding `LEGACY` would leave `Status` with no cases. Swift requires
at least one case in an enum with a raw value.

```graphql
enum Status { LEGACY @deprecated(reason: "Retired") }
type Query { status: Status! }
```

You can keep the default `include` policy, add a non-deprecated case or stop selecting
`status`. Codegen skips unused enums.

### Custom scalar mappings

Codegen either declares a schema typealias or uses the Swift type directly. The distinction
determines which name must be visible in generated code.

```swift
Configuration.Output.Schema.Scalars.scalars(scalarMapping: [
    "Date": .scalar(typeName: "Date", module: .module(name: "Foundation", prefix: true)),
    "UserID": .scalar(typeName: "UserID", module: .module(name: "Models")),
    "Double": .scalar(typeName: "Swift.Double"),
    "Int64": .scalar(typeName: "Swift.Int64"),
])
```

**Schema typealiases.** The `Date` mapping imports Foundation in `Schema.swift` and declares
`typealias Date = Foundation::Date` at the schema access level. Generated inputs and responses
always use `Date`. A nested type named `Foundation` is harmless because only the schema uses
the module name. A property named `Date` can also coexist with the alias.

Codegen reports the same name and access conflicts for aliases as for other schema types.

| Conflict | Fix |
| --- | --- |
| `date: viewer { name }` creates a nested `Date` where a field needs the alias | Change the field alias to `dateDetails: viewer { name }`. |
| A top-level fragment named `Date` conflicts with the alias | Rename the fragment, for example to `DateDetails`. |
| A public document exposes an internal `Date` alias | Set `output.schema.accessLevel` to `.public` or make the document internal. |

`prefix: true` qualifies the alias target. Give the type name relative to the module, as in
`typeName: "Date"` with `module: .module(name: "Foundation", prefix: true)`. Including
`Foundation.` in the type name would repeat the module. Codegen also qualifies same-name
imported targets with the default `prefix: false` to avoid self-references, as in
`typealias UserID = Models::UserID`. Neither setting resolves a conflict with the alias itself.

A dotted target can name a generated type such as `Profile.Details`. For an imported target
such as `Foundation.Date`, add `Foundation` to `output.schema.importedModules` or configure
the mapping’s `module` as shown above. Codegen checks for conflicts with configured schema
imports, modules imported by other generated scalar aliases, and the implicit `Swift`
module. If a generated type hides a module in a dotted target, change only the separator
after the module name, for example from `Foundation.Date` to `Foundation::Date`.
Imports in `output.documents.importedModules` apply only to operation and fragment files.

**Pass-through scalars.** A mapping from `Double` to `Double` has no schema alias. If a fragment
or nested type hides `Double`, use `.scalar(typeName: "Swift.Double")` or rename the conflicting
declaration. Without a `module` setting, both `Swift.Double` and `Swift::Double` emit
`Swift::Double` directly. The same rule applies to `Int64`.

With an explicit `Swift` module, only an exact type name match passes through. For example,
mapping `Double` to `.scalar(typeName: "Swift.Double", module: .module(name: "Swift"))`
preserves `typealias Double = Swift.Double` at the schema access level. If a fragment named
`Swift` hides the module, use `.scalar(typeName: "Swift::Double", module: .module(name: "Swift"))`
to keep the alias. Using `typeName: "Double"` with `prefix: true` would make the scalar
pass through and remove the alias. Codegen rejects a repeated `Swift` qualifier.

For an external type such as `UserID`, rename the conflicting field or fragment.
Adding the `Models` module creates a `UserID` alias that still needs to be visible.

For unions and interfaces, codegen checks each case separately. A nested `Double` in
the `Person` case can coexist with a `Double` scalar in the `Bot` case. A nested type
declared on the enclosing enum is visible in every case.

Built-in GraphQL scalars such as `Float` still qualify automatically.

**Generated support types.** A bare mapping can refer to the generated `JSONValue` type
in responses. It conforms to `Decodable` and `Sendable` only. Set
`output.documents.modelConformances = ["Sendable"]` to remove the default `Encodable`
and `Hashable` requirements. Codegen always adds `Decodable`.

**Fragment keys.** Codegen reserves unqualified pass-through scalar names across all
fragments. If an operation or fragment uses a scalar mapped from `Key` to `Key`, every
fragment uses a key name such as `Key_`, even when it does not reference the scalar.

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

Codegen checks these requirements for queries and mutations. It also checks subscriptions
if you enable `subscriptionSupport`.

- Response models and named fragments always conform to `Decodable`. By default,
  `output.documents.modelConformances` adds `Encodable`, `Sendable` and `Hashable`.
  If a custom scalar only supports decoding, you can remove `Encodable`.
  Keep `Sendable` for HTTP and `Encodable` if you want to [save responses](Selections.md#restoring-saved-response-data).
- If your operation takes variables, its `Variables` type must conform to `Encodable` and `Sendable`.

If you [use your own transport](HTTP.md#custom-transports), you can turn off HTTP support.

### Handwritten operations

You can also use the generated HTTP client with operations you write yourself.
`GraphQLQuery` and `GraphQLMutation` both inherit from `GraphQLSingleResponseOperation`.
That protocol and `GraphQLSubscription` both inherit from `GraphQLOperation`.
The available request methods depend on which kinds of operations your documents contain.

Each operation needs a `Data` type that conforms to `Decodable` and `Sendable`, along with
`extensions`, `operationName` and `variables`. Include a static `document` unless your client
uses registered operations exclusively.

- For an anonymous operation, use `static let operationName: String? = nil`.
- For an operation without variables, use `let variables: Never? = nil`.
- For [registered operations](HTTP.md#registered-operations), set `operationIdentifier` to the ID in the server’s manifest.
- For [automatic persisted queries](HTTP.md#automatic-persisted-queries), set `operationIdentifier`
  to the lowercase hexadecimal SHA-256 hash of the exact UTF-8 document you send on retry.
  Include fragments and whitespace.

With runtime hashing, you can use `static let operationIdentifier = computeOperationIdentifier(for: document)`
to compute the hash once. If you chose `.codegen`, supply the ID yourself.

## Files and schema sources

### Document filenames

- **Shared output directory** — Codegen ignores case when comparing filenames, so
  `Users/Details.graphql` and `Teams/details.graphql` conflict. Rename one of them or use
  `.definition` to generate each file next to its source.
- **Anonymous operations** — Codegen uses the filename to name the Swift type. If the filename
  has no letters, digits or underscores, give the operation a name or rename the file.
  For example, change `---.graphql` to `Viewer.graphql`.

### Schema sources

The SwiftPM build-tool plugin cannot fetch a remote schema. Point `schemaSource` at a checked-in
SDL or introspection JSON file.

With the CLI, set `input.schemaSource` to the endpoint URL and put any request headers in
`input.schemaHeaders`. The endpoint must support September 2026 introspection.
For older servers, use an SDL file.

When exporting JSON, request `directives(includeDeprecated: true)` with `isDeprecated` and
`deprecationReason` to preserve directive deprecations.
