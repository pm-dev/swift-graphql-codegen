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

    private var isPublic: Bool {
        configuration.output.documents.accessLevel == .public
    }

    func buildable() throws -> SwiftTypeBuildable {
        let selection = resolvedFragment.resolvedSelectionSet
        if !selection.responseCases.isEmpty {
            let options = configuration.output.documents.fragments
            return try ResponseEnumBuilder(
                selection: selection,
                context: context,
                immutable: options.immutable,
                isPublic: isPublic,
                conformances: OrderedSet(options.conformances),
                configuration: configuration
            )
            .build(name: typeName.source)
        }
        var fragmentStruct = SwiftStructBuilder(
            description: fragment.ast.description?.value,
            isPublic: isPublic,
            name: typeName.source,
            conformances: configuration.output.documents.fragments.conformances
                .map(configuration.output.typeNames.conformance)
        )
        do {
            try fragmentStruct.addSelectionSet(
                resolvedFragment.resolvedSelectionSet,
                context: context,
                immutable: configuration.output.documents.fragments.immutable,
                isPublic: isPublic,
                conformances: OrderedSet(configuration.output.documents.fragments.conformances),
                configuration: configuration
            )
        } catch let error as SelectionSetError {
            throw error.diagnostic(in: document, definition: "fragment '\(fragment.ast.name.value)'")
        }
        return fragmentStruct
    }
}
