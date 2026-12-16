import OrderedCollections

struct FragmentBuilder {
    let configuration: Configuration
    let document: Document
    let resolvedFragment: ResolvedFragment
    let typeName: SwiftTypeIdentifier
    let includesSelectionSet: Bool

    private var fragment: Document.Fragment {
        resolvedFragment.fragment
    }

    private var isPublic: Bool {
        configuration.output.documents.accessLevel == .public
    }

    func buildable() throws -> SwiftTypeBuildable {
        var fragmentStruct = SwiftStructBuilder(
            description: fragment.ast.description?.value,
            isPublic: isPublic,
            name: typeName.source,
            conformances: includesSelectionSet ? configuration.output.documents.fragments.conformances
                .map(configuration.output.typeNames.conformance) : []
        )
        if includesSelectionSet {
            try addSelectionSet(to: &fragmentStruct)
        }
        return fragmentStruct
    }

    private func addSelectionSet(to fragmentStruct: inout SwiftStructBuilder) throws {
        do {
            try fragmentStruct.addSelectionSet(
                resolvedFragment.resolvedSelectionSet,
                immutable: configuration.output.documents.fragments.immutable,
                isPublic: isPublic,
                conformances: OrderedSet(configuration.output.documents.fragments.conformances),
                configuration: configuration
            )
        } catch let error as SelectionSetError {
            throw error.diagnostic(in: document, definition: "fragment '\(fragment.ast.name.value)'")
        }
    }
}
