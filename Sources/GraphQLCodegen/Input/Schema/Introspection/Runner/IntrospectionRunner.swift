import Foundation

struct IntrospectionRunner {
    let query: String
    let endpoint: URL
    let headers: [String: String]
    let urlSession: URLSession

    func run() async throws -> Data {
        let urlRequest = try request()
        let (data, response) = try await urlSession.data(for: urlRequest)
        guard let response = response as? HTTPURLResponse else {
            throw Codegen.Error(description: "The introspection endpoint did not return an HTTP response.")
        }
        guard (200..<300).contains(response.statusCode) else {
            var message = "The introspection endpoint returned HTTP \(response.statusCode).\n\(endpoint)"
            if let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let errors = try? IntrospectionDocument.errorDescription(in: body) {
                message += "\n\(errors)"
            }
            throw Codegen.Error(description: message)
        }
        return data
    }

    func request() throws -> URLRequest {
        var urlRequest = URLRequest(url: endpoint)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "content-type")
        urlRequest.setValue("application/graphql-response+json, application/json;q=0.9", forHTTPHeaderField: "accept")
        for (field, value) in headers {
            urlRequest.setValue(value, forHTTPHeaderField: field)
        }
        urlRequest.httpBody = try JSONEncoder().encode(["query": query])
        return urlRequest
    }
}
