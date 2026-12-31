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

    struct Mask {
        let storage: String
        let reader: String
        let needsReader: Bool
    }

    let selection: ResolvedSelectionSet
    let typename: String?
    let markerKeys: OrderedSet<String>
    let names: Set<String>
    let masks: [String: Mask]
    let flags: OrderedDictionary<SelectionCondition, Flag>

    init(
        _ selectionSet: ResolvedSelectionSet,
        payload: ResponseCase? = nil,
        preserveMarkers: Bool,
        external: (String) -> Bool = { _ in false },
    ) {
        let selection = payload?.selection ?? selectionSet
        self.selection = selection
        self.typename = payload?.typename
        var markers = preserveMarkers ? payload?.markerKeys ?? [] : []
        var reserved = Set(selection.keys)
        var candidates: OrderedDictionary<SelectionCondition, Flag> = [:]
        for (key, item) in selection {
            markers.formUnion(item.markerKeys())
            guard selection.needsSelectionFlag(item) else { continue }
            let suffix = key
                .split(separator: ".")
                .map { String($0).capitalizedFirst }
                .joined(separator: "_")
            // Expansion scopes the first use. Shorter names only change the Swift spelling.
            var flag = candidates[item.condition] ?? Flag(key: key, suffix: suffix)
            if suffix.count < flag.suffix.count { flag.suffix = suffix }
            flag.needsReader = flag.needsReader || external(key)
            candidates[item.condition] = flag
        }

        self.markerKeys = markers
        reserved.formUnion(markers)

        func reserve(_ preferred: String) -> String {
            let name = SwiftTypeNames.availableAlias(preferred, avoiding: reserved.contains)
            reserved.insert(name)
            return name
        }
        var masks: [String: Mask] = [:]
        for (key, item) in selection {
            guard case .field(let field, _) = item, field.isMasked else { continue }
            var storage = key
            if selection[directFieldPath(key)] != nil {
                let preferred = key.hasPrefix("__") ? key : "__" + key
                storage = reserve(preferred)
            }
            masks[key] = Mask(
                storage: storage,
                reader: reserve("__read" + key.capitalizedFirst),
                needsReader: field.projectedBy.contains(where: external),
            )
        }
        self.masks = masks

        self.flags = candidates.mapValues { candidate in
            var flag = candidate
            flag.suffix = SwiftTypeNames.availableAlias(candidate.suffix) {
                reserved.contains("__select" + $0) || reserved.contains("__readSelect" + $0)
            }
            reserved.insert(flag.name)
            if flag.needsReader { reserved.insert(flag.reader) }
            return flag
        }
        self.names = reserved
    }

    func flagName(for condition: SelectionCondition, external: Bool = false) -> String {
        guard let flag = flags[condition] else { preconditionFailure("Missing selection flag") }
        return external ? flag.reader : flag.name
    }
}
