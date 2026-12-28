struct FragmentBuilder {
    let context: DocumentContext
    let configuration: Configuration
    let document: Document
    let resolvedFragment: ResolvedFragment
    let typeName: SwiftTypeIdentifier

    private var fragment: Document.Fragment {
        resolvedFragment.fragment
    }

    func buildable() throws -> SwiftTypeBuildable {
        let models = ResponseModelBuilder(context: context, configuration: configuration)
        do {
            return try models.build(
                name: typeName.source,
                description: fragment.ast.description?.value,
                selection: resolvedFragment.resolvedSelectionSet,
            )
        } catch let error as SelectionSetError {
            throw error.diagnostic(in: document, definition: "fragment '\(fragment.ast.name.value)'")
        }
    }
}
