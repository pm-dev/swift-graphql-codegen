import OrderedCollections

/// A projection path identifies a use. All uses of the same condition share one stored flag.
struct SelectionProperties {
    struct Flag {
        let key: String
        var suffix: String
        var needsReader = false

        var name: String { "__select" + suffix }
        var reader: String { "__readSelect" + suffix }
    }

    let flags: OrderedDictionary<SelectionCondition, Flag>

    init(_ selection: ResolvedSelectionSet, external: (String) -> Bool = { _ in false }) {
        var candidates: OrderedDictionary<SelectionCondition, Flag> = [:]
        for (key, item) in selection where selection.needsSelectionFlag(item) {
            let suffix = key.split(separator: ".").map { String($0).capitalizedFirst }.joined(separator: "_")
            // Expansion scopes the first use. Shorter names only change the Swift spelling.
            var flag = candidates[item.condition] ?? Flag(key: key, suffix: suffix)
            if suffix.count < flag.suffix.count { flag.suffix = suffix }
            flag.needsReader = flag.needsReader || external(key)
            candidates[item.condition] = flag
        }

        var reserved = Set(selection.keys)
        self.flags = candidates.mapValues { candidate in
            var flag = candidate
            flag.suffix = SwiftTypeNames.availableAlias(candidate.suffix) {
                reserved.contains("__select" + $0) || reserved.contains("__readSelect" + $0)
            }
            reserved.insert(flag.name)
            return flag
        }
    }

    func flagName(for condition: SelectionCondition, external: Bool = false) -> String {
        guard let flag = flags[condition] else { preconditionFailure("Missing selection flag") }
        return external ? flag.reader : flag.name
    }
}
