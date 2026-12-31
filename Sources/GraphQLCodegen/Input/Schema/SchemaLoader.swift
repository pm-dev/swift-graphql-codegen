import Foundation

struct SchemaLoader {
    private struct LoadedIntrospection {
        let schema: __Schema
        let schemaJSON: String
    }

    let configuration: Configuration
    let graphQLJS: GraphQLJS
    let urlSession: URLSession

    func load() async throws -> LoadedSchema {
        let introspection = try await loadIntrospection()
        let projectedSchema = introspection.schema.applying(configuration.input.deprecationPolicy)
        let astCache = TypeASTCache(projectedSchema)
        let schema = Schema(
            queryTypeRef: projectedSchema.queryType,
            mutationTypeRef: projectedSchema.mutationType,
            subscriptionTypeRef: projectedSchema.subscriptionType,
            typeCache: TypeCache(astCache),
        )
        return LoadedSchema(schema: schema, schemaJSON: introspection.schemaJSON)
    }

    private func loadIntrospection() async throws -> LoadedIntrospection {
        switch configuration.input.schemaSource {
        case .introspectionEndpoint(
            let endpoint,
            let headers,
        ):
            try await loadSchemaFromIntrospectionEndpoint(
                endpoint: endpoint,
                headers: headers,
            )
        case .JSONSchemaFile(let schemaFile):
            try loadSchemaFromJSONFile(schemaFile)
        case .SDLSchemaFile(let schemaFile):
            try loadSchemaFromSDLFile(schemaFile)
        }
    }

    private func loadSchemaFromIntrospectionEndpoint(
        endpoint: URL,
        headers: [String: String],
    ) async throws -> LoadedIntrospection {
        let data = try await IntrospectionRunner(
            query: graphQLJS.introspectionQuery(),
            endpoint: endpoint,
            headers: headers,
            urlSession: urlSession,
        ).run()
        return try decodeIntrospection(data, source: endpoint)
    }

    private func loadSchemaFromJSONFile(_ schemaFile: URL) throws -> LoadedIntrospection {
        try decodeIntrospection(Data(contentsOf: schemaFile), source: schemaFile)
    }

    private func decodeIntrospection(_ data: Data, source: URL) throws -> LoadedIntrospection {
        let response = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        if let errors = try IntrospectionDocument.errorDescription(in: response) {
            throw Codegen.Error(description: "GraphQL introspection failed:\n\(errors)")
        }
        let schemaData: Data
        if let wrapped = response?["data"] as? [String: Any] {
            schemaData = try JSONSerialization.data(withJSONObject: wrapped)
        } else {
            schemaData = data
        }
        let introspection = try JSONDecoder().decode(IntrospectionDocument.self, from: schemaData)
        return try LoadedIntrospection(
            schema: introspection.__schema,
            schemaJSON: decodeUTF8(schemaData, source: source),
        )
    }

    private func loadSchemaFromSDLFile(_ schemaFile: URL) throws -> LoadedIntrospection {
        let source = try GraphQLSource(contentsOf: schemaFile)
        let jsonSchema = try source.parse(graphQLJS.convertSDLSchema)
        let introspection = try JSONDecoder().decode(IntrospectionDocument.self, from: jsonSchema.data)
        return LoadedIntrospection(schema: introspection.__schema, schemaJSON: jsonSchema.text)
    }

    private func decodeUTF8(_ data: Data, source: URL) throws -> String {
        guard let string = String(data: data, encoding: .utf8) else {
            throw Codegen.Error(description: "Schema source is not valid UTF-8: \(source)")
        }
        return string
    }
}
