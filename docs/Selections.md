# Fragments and conditional selections

## Named and inline fragments

In the [Star Wars schema](../StarwarsExample/server/src/schema.graphql), every character has
an ID and a name. The `details` fragment selects both. The inline fragments ask for a Jedi’s
lightsaber color or a droid’s primary function.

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

Once you’ve decoded the response into `data` (`HeroDetailsQuery.Data`), use
`hero.fragment(.details)` to read the fields every character shares. Switch on `hero`
to read the fields specific to a Jedi or a droid.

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

In this query, every hero has `details`, so `hero.fragment(.details)` returns `Details`.
Where you put a directive determines which value becomes optional.

- Add `@include` to `hero` and you’ll need to unwrap the hero. Once you do, its details are always available.
- Add `@include` to `...details` and you can get a hero without its details. Then `hero.fragment(.details)` returns `nil`.

A type condition can also make a fragment optional. If you spread the same fragment several
times, you’ll get its value whenever at least one spread applies.

The generated model stores each response key once, even if several fragments select it.
Building a fragment can involve reading every item in a list, so save the result if you’ll
use it more than once.

### Choosing a fragment mode

Use `output.documents.fragmentMode` to choose how you read named fragments in Swift.
All three modes send the same GraphQL document and use the same persisted operation ID.

| Mode | Read the name with | Generates a reusable `Details` type |
| --- | --- | --- |
| `masked` (default) | `hero.fragment(.details).name` | Yes |
| `unmasked` | `hero.name` or `hero.fragment(.details).name` | Yes |
| `mergedOnly` | `hero.name` | No |

If you use fragments just to organize your GraphQL documents, try
`.documents(fragmentMode: .mergedOnly)` in Swift or set `"fragmentMode": "mergedOnly"`
under `output.documents` in JSON. Codegen skips the Swift fragment types and methods.

With masking, you can still read nested fragments directly. If `details` also includes
`...identity`, both `hero.fragment(.identity)` and `details.fragment(.identity)` work.

### Switching on concrete types

The example above has a case for each type the query singles out. If the server adds
another kind of character, you’ll get `.other`. If your query asks for the same fields on
every character without any type conditions, codegen generates a struct. See
[fragment type conditions](Limitations.md#fragment-type-conditions) for how the decoder
tells types apart.

To create a test fixture, decode a sample response. Response models and named fragments
don’t have public memberwise initializers. If you need to edit a value, copy it into local
state and pass the updated value to a mutation.

## Conditional selections

These examples use the [test schema](../Tests/Fixtures/Plugin/schema.graphqls).
When codegen can tell that a field or fragment will always be skipped, it leaves it out
of the Swift model. This works the same way in all three fragment modes.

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

Here, `viewer` exposes only `id`. The query always skips `name` and never includes `Details`.
If every use of `Details` is skipped this way, codegen omits the Swift type too.
The GraphQL document still contains the directives and the fragment definition.

### Overlapping selections

The query below asks for `displayName` twice, once directly and once through `FriendName`.
What happens if you skip one of those selections?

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

With `hide` and `show` both set to `true`, the query skips the first `displayName` but
includes `FriendName`. The server still returns the name.

- In `masked` mode, `friend.displayName` is `nil`. Read the name with `friend.fragment(.friendName)?.displayName`.
- In `unmasked` and `mergedOnly` modes, `friend.displayName` returns the name if either part of the query asks for it.

### Decoding conditional fields

The HTTP client passes directive variables and their defaults to the decoder for you.
If you’re decoding just the JSON under `data`, call `response(from:)` on the original query.
Here’s what you’ll see in the default `masked` mode.

```swift
import Foundation

let query = SharedNameQuery(show: true, hide: true)
let json = Foundation.Data(#"{"viewer":{"friends":[{"id":"1","displayName":"Leia"}]}}"#.utf8)
let responseData = try query.response(from: json)
let friend = responseData.viewer.friends[0]
assert(friend.displayName == nil)
assert(friend.fragment(.friendName)?.displayName == "Leia")
```

If the query skips a field everywhere, the decoder sets it to `nil` without reading it.
For fields the query requests, the result depends on whether the field is nullable.

- **Nullable** — A missing key and an explicit null both decode as `nil`.
- **Non-null** — A missing key throws `DecodingError.keyNotFound`. An explicit null throws `DecodingError.valueNotFound`.

### Restoring saved response data

Response models and fragments conform to `Encodable` by default. The saved JSON contains
`"displayName":"Leia"` just once. It doesn’t say which part of the query asked for the name.
Use the original query and variable values to restore the response.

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

If you use your own decoder or turn off HTTP support, pass the query’s decoding context
through `userInfo`. That’s how the decoder knows which fields and fragments to include.

```swift
let decoder = Foundation.JSONDecoder()
decoder.userInfo[.graphQLResponseDecodingContext] = query.responseDecodingContext
let decoded = try decoder.decode(SharedNameQuery.Data.self, from: json)
```

The decoder needs only the variables that affect the Swift model. For example, in
`mergedOnly` mode it can ignore variables used only by `fragment(_:)` methods.
If a required variable is missing, you’ll get a `DecodingError.dataCorrupted` error with
the variable name and the coding path to the affected model.

If you reuse this response type in a handwritten operation, apply any defaults before you
pass the directive variables to `responseDecodingContext`.
