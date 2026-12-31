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
| A schema type clashes with `Data` or `Variables` in the same scope | Rename the schema type or qualify a same-name custom scalar. |
| A nested type named `GraphQLEnum` hides the wrapper for an enum field such as `GraphQLEnum<Status>` | Change the object alias. Qualifying a custom scalar named `GraphQLEnum` only affects fields of that scalar type. |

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

A bare mapping such as `.scalar(typeName: "Double")` works until a fragment or nested response
type named `Double` hides the Swift type. Codegen then reports the conflict. Built-in GraphQL
scalars such as `Float` still receive automatic qualification.

Qualify the mapping explicitly, or rename the conflicting definition. For a nested type,
a GraphQL field alias changes the generated name. A property alone can share the scalar's name.

```swift
Configuration.Output.Schema.Scalars.scalars(scalarMapping: [
    "Double": .scalar(typeName: "Swift.Double"),
    "Int64": .scalar(typeName: "Swift.Int64"),
    "Date": .scalar(typeName: "Date", module: .module(name: "Foundation", prefix: true)),
    "UserID": .scalar(typeName: "UserID", module: .module(name: "Models", prefix: true)),
])
```

For the `Date` mapping above, `Schema.swift` imports Foundation and declares
`typealias Date = Foundation::Date` at the configured schema access level. Generated inputs
and responses use `Date` wherever the alias is visible, even inside a type named `Foundation`.

| When the alias is unavailable | How codegen refers to the scalar |
| --- | --- |
| A nested type is named `Date` | Only references in that scope use `Foundation::Date`. The schema alias stays available elsewhere. |
| A top-level fragment is named `Date` | Codegen omits the alias and uses `Foundation::Date` directly. |
| A public document would expose an internal alias | The public document uses `Foundation::Date`. Schema inputs can still use `Date`. |

With `prefix: false`, codegen qualifies the alias target to avoid a self-reference.
If a field cannot use that alias, set `prefix: true`, rename the conflicting type, or
make the schema public if access is the issue. A bare `URL` mapping with Foundation
imported into the schema keeps its existing `URL` alias.

A dotted name can refer to a nested type in a generated fragment. Mapping `Payload`
to `Profile.Details` generates `typealias Payload = Profile.Details`. This also works for
a fragment named `Swift` or `Foundation`. Importing Foundation only in
`output.documents.importedModules` leaves `Foundation.Details` pointing to the fragment.

For an imported type, supply `module` as shown above. If you write `Foundation.Date`
directly in `typeName`, add `Foundation` to `output.schema.importedModules`. This works
both for `Date` and for a differently named scalar such as `Timestamp`, which generates
`typealias Timestamp = Foundation.Date` in `Schema.swift`. If a generated type hides
the module name where the alias is declared, use `Foundation::Date` or `prefix: true`.

For a same-name Swift mapping such as `Double` to `Swift.Double`, codegen uses
`Swift::Double` directly. For a different scalar name, codegen keeps the spelling you
supply in the alias. Use `Swift::Double` to select the standard library even when a
fragment is named `Swift`.

If the fragment `Details` uses an unqualified scalar named `Key`, even in a nested
selection, codegen names its fragment key `Details.Key_` to keep the scalar visible.
Other fragments keep their usual key names. If `Details` uses the schema alias `UserID`
for `Key.UserID`, the fragment keeps `Details.Key` because only the schema refers to `Key`.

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
