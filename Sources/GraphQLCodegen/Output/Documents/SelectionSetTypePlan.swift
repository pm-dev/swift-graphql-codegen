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

    let declarations: [Declaration]
    let fields: [ResolvedField]
    let markerKeys: OrderedSet<String>

    init(
        selectionSet: ResolvedSelectionSet,
        markerKeys: OrderedSet<String> = [],
    ) {
        var declarations: [Declaration] = []
        var fields: [ResolvedField] = []
        var markerKeys = markerKeys
        for (responseKey, selection) in selectionSet {
            markerKeys.formUnion(selection.markerKeys())
            guard case .field(let field, _) = selection else { continue }
            fields.append(field)
            if field.type.unwrappedMap() != nil {
                declarations.append(
                    Declaration(
                        name: SwiftTypeIdentifier(capitalizing: responseKey),
                        origin: .responseKey(responseKey),
                    ),
                )
            }
        }
        declarations.append(Declaration(name: .codingKeys, origin: .codingKeys))
        self.declarations = declarations
        self.fields = fields
        self.markerKeys = markerKeys
    }
}
