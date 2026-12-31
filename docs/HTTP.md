# HTTP requests

The generated client sends queries and mutations by POST and includes the full GraphQL
document by default. The [README](../README.md#swift-graphql-codegen) shows how to run a query.

To change the defaults, use `HTTPSupport` in Swift or `output.support.httpSupport` in JSON.

## Customizing requests

Use the `configure` closure to add headers, set a timeout or change the URL. For example,
here’s how to add an `X-Client` header and a 15-second timeout to the request in `fetchHero()`.

```swift
let request = try GraphQLRequest(operation: query, endpoint: endpoint) {
    $0.setValue("MyAPI", forHTTPHeaderField: "X-Client")
    $0.timeoutInterval = 15
}
```

The closure runs once, after the client sets the default `Accept` header, so you can override
that header too. If the client retries the request, it reuses your settings.

The client then sets the HTTP method, body and content type. For GET requests, it adds the
GraphQL parameters to the URL. You can inspect the final request at `request.urlRequest`.

## Choosing a method

When you set `enableGETQueries` to `true`, queries and subscriptions default to GET.
Mutations always use POST.

For queries, the setting also changes which initializer you use.

| `enableGETQueries` | How to send a query |
| --- | --- |
| `false` (default) | `try GraphQLRequest(operation: query, endpoint: endpoint)` |
| `true` | `try GraphQLRequest(query: query, endpoint: endpoint)` |

If you’ve enabled GET but want to send a long query by POST, keep the `query:` label and
pass `method: .post()`. Mutations always use `operation:` and subscriptions always use `subscription:`.

## Subscriptions

Set `subscriptionSupport` to `true` to receive updates over server-sent events.
Keep the default `Accept: text/event-stream` header.

The [Star Wars server](../StarwarsExample/server/README.md) sends `NEW_HOPE` once and then closes
the stream. To try it, add the [subscription](../StarwarsExample/client-cli/iOS/GraphQL/FavoriteEpisodeChangedSubscription.graphql)
to your GraphQL documents and regenerate the client.

```swift
let request = try GraphQLRequest(subscription: FavoriteEpisodeChangedSubscription(), endpoint: endpoint)
let stream = try await URLSession.shared.subscribe(request)
for try await result in stream {
    if let episode = result.data?.favoriteEpisodeChanged {
        print(episode)
    }
}
```

## Automatic persisted queries

If your server supports automatic persisted queries (APQ), the client can send a hash in
place of the full document. If the server reports a cache miss, `URLSession.request(_:decoder:)`
retries once with both the document and the hash. This works for queries and mutations.
Subscriptions still send the full document.

In the [Swift API example](../README.md#swift-api), add
`HTTPSupport: .httpSupport(persistedOperations: .automatic())` to the `.support(...)` call.
For the plugin or CLI, use this value for `output.support.httpSupport`.

```json
{
  "persistedOperations": { "strategy": "automatic" }
}
```

POST requests reuse the same body encoder on retry. The built-in GET encoder switches to POST
so the full document stays out of the URL. It keeps the same JSON encoder. Custom GET encoders
retry with GET by default.

You can change this behavior when you create the request.

- To send the document right away, pass `automaticPersistedOperations: false` for mutations
  and POST-only queries. For queries with GET enabled, pass `automaticPersistedOperations: .disabled`.
- To choose how a query retries when GET is enabled, pass a method and encoder explicitly,
  for example `automaticPersistedOperations: .enabled(retryWith: .post(bodyEncoder))`.

## Registered operations

If you register operations on the server ahead of time, use `.registered()` in Swift or set
`"strategy": "registered"` in JSON. The client sends the operation’s ID and leaves out the
`query` field. If the server doesn’t recognize the ID, the client won’t retry with the document.

**Publish the manifest before you deploy the client.** The manifest tells the server which
document goes with each ID. The plugin, CLI and `Codegen.run()` generate only the Swift files.

To write the manifest, use the [Swift API](../README.md#swift-api) with the same schema,
operations and formatting settings you used to generate the client. Add these lines after
`try await codegen.run()`.

```swift
let manifest = URL(fileURLWithPath: "registered-operations.json")
try await codegen.generatePersistedOperationManifestFile(at: manifest)
```

This example saves the manifest in the current directory. The [Star Wars generator](../StarwarsExample/client-swift-api/Packages/GraphQL/Sources/Codegen/Codegen.swift)
saves it directly in the [server project](../StarwarsExample/server/README.md#development).

Regenerate and publish the manifest whenever the generated document changes. Even small
changes to whitespace or [type markers](Limitations.md#fragment-type-conditions) can change the ID.

If your development server also accepts unregistered operations, set `allowUnregisteredOperations`
to `true` when you generate the client. You can then pass `useRegisteredOperation: false`
when you create a request to send the full document.

## When to hash operation documents

By default, both APQ and registered operations use `operationIdentifierGeneration: .runtime`.
The first time you use an operation’s ID, the client uses CryptoKit to hash the document
with SHA-256. It reuses that ID for subsequent requests. Choose `.codegen` to embed the ID
in the generated Swift code and avoid a runtime dependency on CryptoKit.

| Strategy | Runtime hashing | Codegen hashing |
| --- | --- | --- |
| Automatic | Keeps the document for retries | Keeps the document for retries |
| Registered with `allowUnregisteredOperations` | Keeps the document for optional use | Keeps the document for optional use |
| Registered only | Keeps the document for hashing | Omits the document |

If you only send registered operations, you can leave the documents out of your app.
In Swift, use `.registered(operationIdentifierGeneration: .codegen)`. In JSON, use the
following settings under `output.support.httpSupport.persistedOperations`.

```json
{
  "strategy": "registered",
  "operationIdentifierGeneration": "codegen"
}
```

## Custom transports

To generate models without the HTTP client, pass `HTTPSupport: nil` in Swift or set
`output.support.httpSupport.enabled` to `false` in JSON. When decoding conditional fields,
[supply the operation’s decoding context](Selections.md#custom-decoders).

To use the generated client with your own operation types, see
[handwritten operations](Limitations.md#handwritten-operations).
