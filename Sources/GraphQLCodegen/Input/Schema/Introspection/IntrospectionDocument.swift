import Foundation

struct IntrospectionDocument: Decodable {
    static func errorDescription(in response: [String: Any]?) throws -> String? {
        guard let errors = response?["errors"] as? [Any], !errors.isEmpty else { return nil }
        let data = try JSONSerialization.data(withJSONObject: errors)
        let issues = try JSONDecoder().decode([GraphQLIssue].self, from: data)
        return issues.map(\.description).joined(separator: "\n")
    }

    let __schema: __Schema
}
