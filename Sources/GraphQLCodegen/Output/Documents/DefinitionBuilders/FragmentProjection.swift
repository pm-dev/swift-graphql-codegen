/// Each fragment has its own parameter type so overload resolution preserves optionality.
struct FragmentProjection {
    let name: String
    let selection: ResolvedSelectionSet
    let keyCase: String

    private let type: String
    private let keyType: String

    init(name: String, selection: ResolvedSelectionSet, declaration: SwiftTypeIdentifier, types: SwiftTypeNames) {
        self.name = name
        self.selection = selection
        self.type = types.fragmentAliases[declaration] ?? declaration.source
        self.keyCase = identifier(name.lowercasedFirst)
        self.keyType = SwiftTypeNames.availableAlias("Key") { candidate in
            types.topLevel.contains(candidate) ||
                (types.isUnqualifiedScalar(candidate) && selection.referencesScalar(named: candidate)) ||
                selection[candidate] != nil ||
                selection[candidate.lowercased()] != nil ||
                selection.responseCases.contains { $0.typeName == candidate }
        }
    }

    func method(optional: Bool) -> String {
        "func fragment(_: \(type).\(keyType)) -> \(type)\(optional ? "?" : "")"
    }

    func build(using models: ResponseModelBuilder, name: SwiftTypeIdentifier, description: String?) throws -> SwiftTypeBuilder {
        var model = try models.build(name: name.source, description: description, selection: selection)
        let access = models.isPublic ? "public " : ""
        model.addEmptyLine()
        model.addLine("\(access)enum \(keyType) { case \(keyCase) }")
        return model
    }
}

extension ResolvedSelectionSet {
    fileprivate func referencesScalar(named name: String) -> Bool {
        values.contains { selection in
            guard case .field(let field, _) = selection else { return false }
            switch field.type.leaf {
            case .scalar(let scalar): return scalar == name
            case .map(let nested): return nested.referencesScalar(named: name)
            }
        }
    }
}
