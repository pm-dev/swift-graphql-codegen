import Foundation

struct SelectionSetScope {
    let documentURL: URL
    let rootOperation: ResolvedOperation?
    let selectionSet: ResolvedSelectionSet
    let conformances: [String]
    let declarations: [SelectionSetTypePlan.Declaration]
    let visibleTypes: [SwiftTypeIdentifier: String]
}

extension ResolvedOperation {
    var nestedTypes: [SwiftTypeIdentifier: String] {
        var types = [SwiftTypeIdentifier.data: "Generated operation response type: Data"]
        if let variables = operation.ast.variableDefinitions, !variables.isEmpty {
            types[.variables] = "Generated operation variables type: Variables"
        }
        return types
    }
}

extension DocumentsWriter {
    func selectionSetScopes(in documents: Configuration.Output.Documents) -> [SelectionSetScope] {
        var scopes: [SelectionSetScope] = []
        for plan in documentPlans {
            func collect(
                _ selectionSet: ResolvedSelectionSet,
                conformances: [String],
                enclosingTypes: [SwiftTypeIdentifier: String] = [:],
                rootOperation: ResolvedOperation? = nil
            ) {
                let types = SelectionSetTypePlan(selectionSet: selectionSet, conformances: conformances)
                var visibleTypes = rootOperation?.nestedTypes ?? enclosingTypes
                for declaration in types.declarations {
                    visibleTypes[declaration.name] = switch declaration.origin {
                    case .codingKeys: "Generated CodingKeys type"
                    case .responseKey(let key): "Response key: \(key)"
                    }
                }
                let scope = SelectionSetScope(
                    documentURL: plan.document.url,
                    rootOperation: rootOperation,
                    selectionSet: selectionSet,
                    conformances: conformances,
                    declarations: types.declarations,
                    visibleTypes: visibleTypes
                )
                scopes.append(scope)
                for field in types.fields {
                    if let nested = field.type.unwrappedMap() {
                        collect(nested, conformances: conformances, enclosingTypes: visibleTypes)
                    }
                }
            }

            for definition in plan.definitions {
                switch definition {
                case .operation(let operation, _):
                    collect(
                        operation.resolvedSelectionSet,
                        conformances: documents.operations.responseData.conformances,
                        rootOperation: operation
                    )
                case .fragment(let fragment, _):
                    collect(fragment.resolvedSelectionSet, conformances: documents.fragments.conformances)
                }
            }
        }
        return scopes
    }
}
