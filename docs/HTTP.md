# HTTP requests

By default, queries and mutations send the full document in a POST request.
The [README](../README.md#swift-graphql-codegen) shows a complete query.
Configure the generated client with `HTTPSupport` in Swift or `output.support.httpSupport` in JSON.

## Customizing requests

Set headers, timeouts or URL parameters in the initializer’s `configure` closure.
It runs once after the default `Accept` header is set and before the request is encoded.
An automatic retry starts from the same configured request. In `fetchHero()`, you can
replace the request initializer with this one.

```swift
let request = try GraphQLRequest(operation: query, endpoint: endpoint) {
    $0.setValue("MyAPI", forHTTPHeaderField: "X-Client")
    $0.timeoutInterval = 15
}
```

The encoder sets the HTTP method, body and content type. For GET it appends GraphQL
parameters to the URL. The encoded request is available as `request.urlRequest`.

## Choosing a method

Set `enableGETQueries` to `true` to use GET by default for queries and enabled subscriptions.
This also changes the initializer label for queries, even if you choose POST for a particular request.

| Operation | Default configuration | With `enableGETQueries` |
| --- | --- | --- |
| Query | `try GraphQLRequest(operation: query, endpoint: endpoint)` | `try GraphQLRequest(query: query, endpoint: endpoint)` |
| Mutation | `try GraphQLRequest(operation: mutation, endpoint: endpoint)` | Same, always POST |
| Subscription with `subscriptionSupport` enabled | `try GraphQLRequest(subscription: subscription, endpoint: endpoint)` | Same, defaults to GET |

For example, to send a long query over POST in a GET-enabled client, use
`try GraphQLRequest(query: query, endpoint: endpoint, method: .post())`.

## Subscriptions

Set `subscriptionSupport` to `true` to generate a server-sent events client for subscription operations.
Keep the default `Accept: text/event-stream` header. The [Star Wars schema](../StarwarsExample/server/src/schema.graphql)
provides a [subscription](../StarwarsExample/client-cli/iOS/GraphQL/FavoriteEpisodeChangedSubscription.graphql)
that sends a single episode and completes.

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

If the server supports automatic persisted queries (APQ), queries and mutations can send a
hash first. On a cache miss, `URLSession.request(_:decoder:)` retries once with the document
and hash. Subscriptions always send the full document with this strategy.

In the [Swift API example](../README.md#swift-api), configure the support output with
`HTTPSupport: .httpSupport(persistedOperations: .automatic())`.
For the plugin or CLI, set `output.support.httpSupport` to the following object.

```json
{
  "persistedOperations": { "strategy": "automatic" }
}
```

- POST requests reuse their body encoder. For mutations and POST-only queries, pass
  `automaticPersistedOperations: false` to send the document immediately.
- The built-in GET encoder retries with POST using the same JSON encoder. Custom GET encoders
  retry with GET by default. For GET-enabled queries, pass `automaticPersistedOperations: .disabled`
  to skip APQ or `.enabled(retryWith: .post(bodyEncoder))` to choose the retry method and encoder.

## Registered operations

For a server that already holds the operation documents, use `.registered()` in place of
`.automatic()` or set `"strategy": "registered"`. The request sends the registered identifier
and omits the `query` field.

**Publish the manifest before deploying the client.** The plugin, CLI and `Codegen.run()`
generate Swift sources only. To export the manifest, use the [Swift API](../README.md#swift-api)
with the same schema, operations and document formatting. Add this call after `codegen.run()`.

```swift
let manifest = URL(fileURLWithPath: "registered-operations.json")
try await codegen.generatePersistedOperationManifestFile(at: manifest)
```

This writes the manifest in the current directory. The [Star Wars generator](../StarwarsExample/client-swift-api/Packages/GraphQL/Sources/Codegen/Codegen.swift)
writes the manifest directly into the [server project](../StarwarsExample/server/README.md#development).
Regenerate and publish it whenever the document bytes change, including changes to minification
or [type markers](Limitations.md#fragment-type-conditions).

For development against a server that accepts arbitrary documents, set
`allowUnregisteredOperations: true` and pass `useRegisteredOperation: false` to the request
initializer. This sends the document immediately. Registered requests never retry automatically.

## When to hash operation documents

Both strategies default to `operationIdentifierGeneration: .runtime`. Generated operations use
CryptoKit to compute the SHA-256 identifier once on first access. Choose `.codegen` to embed
the identifier in Swift and avoid a client dependency on CryptoKit.

| Strategy | Runtime hashing | Codegen hashing |
| --- | --- | --- |
| Automatic | Keeps the document for retries | Keeps the document for retries |
| Registered with `allowUnregisteredOperations` | Keeps the document for optional use | Keeps the document for optional use |
| Registered only | Keeps the document for hashing | Omits the document |

To omit documents from a registered-only client, use `.registered(operationIdentifierGeneration: .codegen)`
or set `output.support.httpSupport.persistedOperations` to the following object.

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
[handwritten operations](Limitations.md#custom-http-model-conformances).
