# Fragments and conditional selections

## Named and inline fragments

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
persisted operation identifier. See [fragment type conditions](Limitations.md#fragment-type-conditions)
for the fields codegen adds to the operation document and when to regenerate a manifest.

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

## Conditional selections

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

When every selection of a field is skipped at runtime, the decoder assigns `nil` without
reading the response value. Selected nullable fields use `decodeIfPresent`, so missing and null values
both decode as `nil`.

Selected non-null fields use Swift’s standard decoding errors. For a missing field,
`DecodingError.keyNotFound` carries the response key separately from the parent’s coding path.
For an explicit `null`, `DecodingError.valueNotFound` includes the field in the coding path.

When decoding needs an `@include` or `@skip` variable, the generated operation provides a
`responseDecodingContext` with the effective Boolean values, including defaults. In `mergedOnly`
mode, the decoder can ignore variables used solely for fragment projections. In `unmasked`
mode, an unconditional sibling can make a variable unnecessary for decoding a fragment field.
The operation still sends these variables to the server.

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
