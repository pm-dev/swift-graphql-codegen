struct GraphQLIssue: Decodable, CustomStringConvertible {
    struct Location: Decodable, CustomStringConvertible {
        let line: Int
        let column: Int

        var description: String {
            "line: \(line), column: \(column)"
        }
    }

    let message: String
    let locations: [Location]

    var description: String {
        """
        \(message)
        \(locations.map(\.description).joined(separator: "\n"))
        """
    }
}
