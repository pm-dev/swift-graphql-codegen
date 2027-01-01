import Foundation

/// Sibling spreads can share a marker. Separate paths to the same response object need distinct markers.
final class FragmentMarkers {
    typealias Insertion = (offset: Int, text: String)

    static func applying(_ insertions: [Insertion], to source: Substring, startingAt start: Int) -> String {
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

    private let scope: String
    private let reserved: Set<String>
    private var markers: [String: Insertion] = [:]
    private var discriminators: [Insertion] = []

    var allocated: some Sequence<String> { markers.keys }

    init(fragmentName: String? = nil, reserving reserved: Set<String>) {
        self.reserved = reserved
        self.scope = fragmentName.map { "_\($0)" } ?? ""
    }

    func add(before offset: Int, on type: String) -> String {
        let base = "__matches\(type.capitalizedFirst)\(scope)"
        var key = base
        var suffix = 2
        while reserved.contains(key) || markers[key] != nil {
            key = "\(base)_\(suffix)"
            suffix += 1
        }
        markers[key] = (offset, "... on \(type) { \(key): __typename } ")
        return key
    }

    func selectTypename(in selectionSet: GraphQLAST.SelectionSet) {
        discriminators.append((selectionSet.loc.start + 1, " __typename "))
    }

    func insertions(for selections: ResolvedSelectionSet) -> [Insertion] {
        // Nested refinements and merged siblings can make an allocated marker redundant.
        guard !markers.isEmpty else { return discriminators }
        let keys = selections.values.flatMap { $0.markerKeys(levelsUp: nil) }
        let usedMarkers = Set(keys).compactMap { markers[$0] }
        return usedMarkers + discriminators
    }
}
