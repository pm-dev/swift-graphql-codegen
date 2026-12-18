import OrderedCollections

struct SelectionSetTypePlan {
    struct Declaration {
        enum Origin {
            case codingKeys
            case responseKey(String)
        }

        let name: SwiftTypeIdentifier
        let origin: Origin
    }

    static func fragmentPropertyName(for fragment: String) -> String {
        "__as" + fragment.capitalizedFirst
    }

    let declarations: [Declaration]
    let fields: [ResolvedField]
    let hasFragments: Bool
    let markerKeys: OrderedSet<String>

    init<S: Sequence>(
        selectionSet: ResolvedSelectionSet,
        conformances: S
    ) where S.Element == String {
        var declarations: [Declaration] = []
        var fields: [ResolvedField] = []
        var hasFragments = false
        var markerKeys: OrderedSet<String> = []
        for (responseKey, selection) in selectionSet {
            switch selection {
            case .field(let field, _):
                fields.append(field)
                if field.type.unwrappedMap() != nil {
                    declarations.append(
                        Declaration(
                            name: SwiftTypeIdentifier(capitalizing: responseKey),
                            origin: .responseKey(responseKey)
                        )
                    )
                }
            case .fragmentSpread(_, let condition) where condition != .always:
                hasFragments = true
                markerKeys.formUnion(condition.markerKeys)
            case .membership(_, let condition):
                hasFragments = true
                markerKeys.formUnion(condition.markerKeys)
            case .fragmentSpread: break
            }
        }
        if !fields.isEmpty || !markerKeys.isEmpty, conformances.contains(where: { conformance in
            SwiftConformanceName(source: conformance).usesCodingKeys
        }) {
            declarations.append(Declaration(name: .codingKeys, origin: .codingKeys))
        }
        self.declarations = declarations
        self.fields = fields
        self.hasFragments = hasFragments
        self.markerKeys = markerKeys
    }
}
