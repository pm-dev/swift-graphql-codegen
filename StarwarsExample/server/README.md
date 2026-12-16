# Star Wars GraphQL server

A static GraphQL API for the Swift Star Wars example, deployed as a Cloudflare Worker.

## Endpoints

- `/graphql` accepts arbitrary GraphQL operations and supports automatic persisted queries (APQ).
- `/graphql-registered` accepts only the operations in [the Swift API manifest](src/registered-operations.generated.json).
- `/graphiql` opens GraphiQL against `/graphql`.

The mutation returns its input without persisting it. The subscription emits `NEW_HOPE` once and then completes.

## Development

```sh
npm install
npm run dev
```

The Worker imports the manifest generated from `../client-swift-api/iOS/GraphQL`.
After changing those operations, run this command from the server directory on macOS and commit the updated manifest before deploying.

```sh
swift run --package-path ../client-swift-api/Packages/GraphQL Codegen
```

Validate the TypeScript and Worker bundle with:

```sh
npm run check
```

## Deployment

Authenticate Wrangler with a Cloudflare account, then deploy to the public `workers.dev` hostname:

```sh
npm run deploy
```
