import OrderedCollections

typealias ResolvedSelectionSet = OrderedDictionary<String, ResolvedSelection>

extension ResolvedSelectionSet {
    /// Expansion preserves projection conditions as membership selections even when
    /// another selection supplies the same field unconditionally.
    var directiveVariableNames: Set<String> {
        values.reduce(into: Set<String>()) { names, selection in
            names.formUnion(selection.condition.directiveVariableNames)
            if case .field(let field, _) = selection, let nested = field.type.unwrappedMap() {
                names.formUnion(nested.directiveVariableNames)
            }
        }
    }
}
