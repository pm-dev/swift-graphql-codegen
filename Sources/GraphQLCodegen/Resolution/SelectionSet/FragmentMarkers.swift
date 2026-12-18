import Foundation

/// Sibling spreads can share a marker. Separate paths to the same response object need distinct markers.
final class FragmentMarkers {
    private(set) var allocated = Set<String>()

    private let scope: String
    private let reserved: Set<String>
    private var insertions: [(offset: Int, text: String)] = []

    init(fragmentName: String? = nil, reserving reserved: Set<String>) {
        self.reserved = reserved
        self.scope = fragmentName.map { "_\($0)" } ?? ""
    }

    func add(before spread: GraphQLAST.FragmentSpread, on type: String) -> String {
        let base = "__matches\(type.capitalizedFirst)\(scope)"
        var key = base
        var suffix = 2
        while reserved.contains(key) || !allocated.insert(key).inserted {
            key = "\(base)_\(suffix)"
            suffix += 1
        }
        insertions.append((spread.loc.start, "... on \(type) { \(key): __typename } "))
        return key
    }

    func selectTypename(in selectionSet: GraphQLAST.SelectionSet) {
        insertions.append((selectionSet.loc.start + 1, " __typename "))
    }

    func applying(to source: Substring, startingAt start: Int) -> String {
        guard !insertions.isEmpty else { return String(source) }
        // Discriminators are added after visiting their children. GraphQL.js offsets count UTF-16 units.
        var result = ""
        var remaining = source
        var position = start
        for (offset, text) in insertions.sorted(by: { $0.offset < $1.offset }) {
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
