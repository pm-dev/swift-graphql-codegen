import Foundation

/// Sibling spreads can share a marker. Separate paths to the same response object need distinct markers.
final class FragmentMarkers {
    private let scope: String
    private var insertions: [(offset: Int, text: String)] = []

    init(fragmentName: String? = nil) {
        self.scope = fragmentName.map { "_\($0)" } ?? ""
    }

    func add(before spread: GraphQLAST.FragmentSpread, on type: String, avoiding aliases: Set<String>) -> String {
        var key = "__gql_\(insertions.count)\(scope)"
        while aliases.contains(key) { key = "_" + key }
        insertions.append((spread.loc.start, "... on \(type) { \(key): __typename } "))
        return key
    }

    func applying(to source: Substring, startingAt start: Int) -> String {
        guard !insertions.isEmpty else { return String(source) }
        // SelectionSetResolver visits spreads in source order. GraphQL.js offsets count UTF-16 units.
        var result = ""
        var remaining = source
        var position = start
        for (offset, text) in insertions {
            let index = String.Index(utf16Offset: offset - position, in: remaining)
            result += remaining[..<index]
            result += text
            remaining = remaining[index...]
            position = offset
        }
        result += remaining
        return result
    }
}
