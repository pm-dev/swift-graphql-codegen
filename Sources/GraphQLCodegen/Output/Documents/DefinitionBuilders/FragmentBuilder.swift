import OrderedCollections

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
        let options = configuration.output.documents.fragments
        let models = ResponseModelBuilder(
            context: context,
            configuration: configuration,
            immutable: options.immutable,
            conformances: OrderedSet(options.conformances),
        )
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
