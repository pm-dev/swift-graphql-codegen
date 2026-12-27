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

    static func reserveFragmentProperty(for fragment: String, in names: inout Set<String>) throws -> String {
        let name = fragmentPropertyName(for: fragment)
        guard names.insert(name).inserted else {
            throw Codegen.Error(description: """
            Fragment '...\(fragment)' conflicts with another selection at Swift property '\(name)'.
            Rename the fragment or change the field alias.
            """)
        }
        return name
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
        if !fields.isEmpty || !markerKeys.isEmpty {
            declarations.append(Declaration(name: .codingKeys, origin: .codingKeys))
        }
        self.declarations = declarations
        self.fields = fields
        self.markerKeys = markerKeys
    }
}
