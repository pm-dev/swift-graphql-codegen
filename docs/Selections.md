# Fragments and conditional selections

## Named and inline fragments

This example uses the [Star Wars schema](../StarwarsExample/server/src/schema.graphql).
Each response key has one stored value, even when several fragments select it.
Call `hero.fragment(.details)` to project the named spread `...details` from those values.
The generated keys let code completion suggest the fragments available on `hero`.

```graphql
query HeroDetails {
  hero {
    ...details
    ... on Jedi { lightSaberColor }
    ... on Droid { primaryFunction }
  }
}
fragment details on Character { id name }
```

Given a decoded `HeroDetailsQuery.Data` value called `data`, switch on its hero.

```swift
let hero = data.hero
let details = hero.fragment(.details)
print(details.id, details.name)
switch hero {
case .jedi(let jedi): print(jedi.lightSaberColor)
case .droid(let droid): print(droid.primaryFunction ?? "Unknown")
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
persisted operation identifier. See [fragment type conditions](Limitations.md#fragment-type-conditions)
for the fields codegen adds to the operation document.

| Mode | Read the name with | Generates a reusable `Details` type |
| --- | --- | --- |
| `masked` (default) | `hero.fragment(.details).name` | Yes |
| `unmasked` | `hero.name` or `hero.fragment(.details).name` | Yes |
| `mergedOnly` | `hero.name` | No |

If you use fragments only to organize GraphQL documents, choose
`.documents(fragmentMode: .mergedOnly)` in Swift or set `"fragmentMode": "mergedOnly"`
under `output.documents` in JSON. This omits the fragment types, `fragment(_:)` methods
and any selection flags used solely by those methods.

Masking hides fields but keeps nested fragment projections available on the same object.
For example, if `details` also spreads `...identity` on the hero, you can call either
`hero.fragment(.identity)` or `details.fragment(.identity)`.

Inline fragments expose fields directly on the matching payload. Only concrete types
distinguished by the selection get a case. Other implementations, including future ones,
share `.other`. Selections that never distinguish a concrete type keep a struct.

Response models and named fragments have no public memberwise initializers. Decode a sample
response to create a test fixture. To edit a value, copy it into local state and pass the
updated value to a mutation.

## Conditional selections

The following examples use the [test schema](../Tests/Fixtures/Plugin/schema.graphqls).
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

### Overlapping selections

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

### Decoding conditional fields

The default HTTP decoder uses the operation’s directive variables, including their default
values. To decode just the JSON under `data`, call `response(from:)` on the same operation.
This example uses the default `masked` mode.

```swift
import Foundation

let query = SharedNameQuery(show: true, hide: true)
let json = Foundation.Data(#"{"viewer":{"friends":[{"id":"1","displayName":"Leia"}]}}"#.utf8)
let responseData = try query.response(from: json)
let friend = responseData.viewer.friends[0]
assert(friend.displayName == nil)
assert(friend.fragment(.friendName)?.displayName == "Leia")
```

With `mergedOnly`, read `friend.displayName` directly. It returns `"Leia"` for these variables.

When every selection of a field is skipped, the decoder assigns `nil` without reading the value.
Selected nullable fields decode as `nil` if missing or null. For selected non-null fields, a
missing key throws `DecodingError.keyNotFound` and an explicit null throws `DecodingError.valueNotFound`.

### Restoring saved response data

Response models and fragments conform to `Encodable` by default. They encode each response key
once, including any type markers. The JSON alone cannot tell you which selection requested
`displayName`. Restore it with the original operation and variable values.

```swift
let bytes = try Foundation.JSONEncoder().encode(responseData)
let restored = try query.response(from: bytes)
let restoredFriend = restored.viewer.friends[0]
assert(restoredFriend.displayName == nil)
assert(restoredFriend.fragment(.friendName)?.displayName == "Leia")
```

Each call creates a fresh decoder. To customize it, use a trailing closure such as
`try query.response(from: bytes) { $0.dateDecodingStrategy = .iso8601 }`.
For a full response including top-level errors and extensions, use
`try GraphQLRequest<SharedNameQuery>.defaultDecoder(query, responseBytes)`.

### Custom decoders

If you supply your own decoder or disable HTTP support, pass the operation’s effective
directive variables through `userInfo` when decoding conditional fields or fragments.

```swift
let decoder = Foundation.JSONDecoder()
decoder.userInfo[.graphQLResponseDecodingContext] = query.responseDecodingContext
let decoded = try decoder.decode(SharedNameQuery.Data.self, from: json)
```

Codegen only requires variables that affect decoding. For example, `mergedOnly` can ignore
variables used solely for fragment projections. A missing required variable throws
`DecodingError.dataCorrupted` with the variable name and the model’s coding path.
Handwritten operations that reuse the response type must supply their effective directive
values in `responseDecodingContext`.
