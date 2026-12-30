# Star Wars Example

The Star Wars example includes three independent clients that demonstrate different ways to generate Swift GraphQL sources.
Each client contains its own `StarwarsExample.xcodeproj` and uses the shared GraphQL schema in `server/src/schema.graphql`.

All three clients preserve source formatting by default. They opt into two different server features.

- The plugin and CLI clients set `output.support.httpSupport.persistedOperations.strategy` to `"automatic"`
  for `/graphql` and use the default runtime hashing. Remove the `persistedOperations` object and regenerate to send full documents to that endpoint.
- The Swift API client uses `.registered(allowUnregisteredOperations: true, operationIdentifierGeneration: .codegen)`.
  It embeds the hashes, retains the documents for fallback, and generates the manifest for `/graphql-registered`.
  If you change the document formatting, [regenerate and deploy the manifest](server/README.md#development)
  so the server recognizes the new IDs.

All three clients use [fragment masking](../docs/Selections.md#named-and-inline-fragments). In
[`HeroQuery.graphql`](client-cli/iOS/GraphQL/HeroQuery.graphql), the `jedi` fragment selects
`lightSaberColor` and spreads `character` for `id` and `name`. The
[view model](client-cli/iOS/StarWarsViewModel.swift) reads those fields through
`jedi.lightSaberColor` and `jedi.fragment(.character).name`.

## Swift API Client

`client-swift-api` generates GraphQL sources directly with the `GraphQLCodegen` Swift API. Its `Codegen` executable creates a
Swift `Configuration` in `client-swift-api/Packages/GraphQL/Sources/Codegen/Codegen.swift`.

Regenerate its checked-in sources from `client-swift-api/Packages/GraphQL`:

```sh
swift run Codegen
```

You can also run the `Codegen` scheme in `client-swift-api/StarwarsExample.xcodeproj`.

## Build-Tool Plugin Client

`client-build-plugin` generates GraphQL sources automatically with `GraphQLCodegenPlugin`. Its `GraphQL` package target reads
`client-build-plugin/Packages/GraphQL/Sources/GraphQL/graphql-codegen.json` and writes generated sources to SwiftPM's plugin
work directory.

Open `client-build-plugin/StarwarsExample.xcodeproj` and build the application. No generated Swift files are checked in.

## Standalone CLI Client

`client-cli` generates GraphQL sources with the standalone `graphql-codegen` executable and the JSON configuration in
`client-cli/Packages/GraphQL/graphql-codegen.json`.

Regenerate its checked-in sources from `client-cli/Packages/GraphQL`:

```sh
./run-codegen
```

You can also run the `graphql-codegen` scheme in `client-cli/StarwarsExample.xcodeproj`.
