struct GraphQLIssue: Decodable, CustomStringConvertible {
    struct Location: Decodable, CustomStringConvertible {
        let file: String?
        let line: Int
        let column: Int

        var description: String {
            if let file { return "\(file):\(line):\(column)" }
            return "line: \(line), column: \(column)"
        }
    }

    let message: String
    let locations: [Location]?

    var description: String {
        let details = locations?.map(\.description) ?? []
        return ([message] + details).joined(separator: "\n")
    }
}
