import Foundation
import OrderedCollections

struct OperationBuilder {
    let httpPlan: HTTPGenerationPlan?
    let configuration: Configuration
    let document: Document
    let resolvedOperation: ResolvedOperation
    let typeName: SwiftTypeIdentifier

    private var operation: Document.Operation {
        resolvedOperation.operation
    }

    private var usesHTTP: Bool {
        httpPlan?.kinds.contains(operation.ast.operation) == true
    }

    private var types: SwiftTypeNames {
        configuration.output.typeNames
    }

    private var isPublic: Bool {
        configuration.output.documents.accessLevel == .public
    }

    func buildable() throws -> SwiftTypeBuildable {
        var operationStruct = makeOperationStruct()
        addOperationNameProperty(to: &operationStruct)
        if !usesHTTP || httpPlan?.includesDocument != false {
            addDocumentProperty(to: &operationStruct)
        }
        if usesHTTP, let httpPlan, httpPlan.needsIdentifier(for: operation.ast.operation) {
            let identifier = httpPlan.hashesAtRuntime
                ? "computeOperationIdentifier(for: document)"
                : SwiftSource(value: resolvedOperation.identifier).singleLineStringLiteral
            operationStruct.addProperty(
                description: nil,
                deprecation: nil,
                isPublic: isPublic,
                isStatic: true,
                immutable: true,
                name: "operationIdentifier",
                value: .assigned(identifier, type: nil)
            )
        }
        addVariablesProperty(to: &operationStruct)
        addResponseDecodingContextProperty(to: &operationStruct)
        addExtensionsProperty(to: &operationStruct)
        addVariablesStruct(to: &operationStruct)
        try addDataStruct(to: &operationStruct)
        return operationStruct
    }

    private func makeOperationStruct() -> SwiftStructBuilder {
        var conformances = configuration.output.documents.operations.conformances.map(types.conformance)
        if usesHTTP {
            switch operation.ast.operation {
            case .query: conformances.append("GraphQLQuery")
            case .mutation: conformances.append("GraphQLMutation")
            case .subscription: conformances.append("GraphQLSubscription")
            }
        }
        return SwiftStructBuilder(
            description: operation.ast.description?.value,
            isPublic: isPublic,
            name: typeName.source,
            conformances: conformances
        )
    }

    private func addOperationNameProperty(to operationStruct: inout SwiftStructBuilder) {
        let value =
            if let operationName = operation.ast.name?.value {
                "\"\(operationName)\""
            } else {
                "nil"
            }
        operationStruct.addProperty(
            description: nil,
            deprecation: nil,
            isPublic: isPublic,
            isStatic: true,
            immutable: true,
            name: "operationName",
            value: .assigned(
                value,
                type: "\(types[.string])?"
            )
        )
    }

    private func addDocumentProperty(to operationStruct: inout SwiftStructBuilder) {
        operationStruct.addProperty(
            description: nil,
            deprecation: nil,
            isPublic: isPublic,
            isStatic: true,
            immutable: true,
            name: "document",
            value: .assigned(
                SwiftSource(value: resolvedOperation.documentText).multilineStringLiteral,
                type: nil
            )
        )
    }

    private func addExtensionsProperty(to operationStruct: inout SwiftStructBuilder) {
        operationStruct.addProperty(
            description: nil,
            deprecation: nil,
            isPublic: isPublic,
            isStatic: false,
            immutable: configuration.output.documents.operations.immutableExtensions,
            name: "extensions",
            value: .unassigned(
                type: "[\(types[.string]): AnyEncodable]?",
                initialized: .direct(defaultValue: "nil")
            )
        )
    }

    private func addResponseDecodingContextProperty(to operationStruct: inout SwiftStructBuilder) {
        guard resolvedOperation.requiresResponseDecodingContext else { return }
        let directiveVariables = (operation.ast.variableDefinitions ?? []).filter { definition in
            resolvedOperation.fragmentDirectiveVariableNames.contains(definition.variable.name.value)
        }
        operationStruct.addProperty(
            description: "Effective Boolean variables used to decode conditional fragment spreads.",
            deprecation: nil,
            isPublic: isPublic,
            isStatic: false,
            immutable: true,
            name: "responseDecodingContext",
            value: .computed(
                responseDecodingContextSource(for: directiveVariables),
                type: "GraphQLResponseDecodingContext"
            )
        )
    }

    private func responseDecodingContextSource(for directiveVariables: [GraphQLAST.VariableDefinition]) -> String {
        let hasOnlyRequiredVariables = directiveVariables.allSatisfy { variable in
            guard case .name("Boolean") = variable.type.typeName else { return false }
            return variable.defaultValue == nil
        }
        if hasOnlyRequiredVariables {
            let entries = directiveVariables.map { variable in
                let name = variable.variable.name.value
                return "\(SwiftSource(value: name).singleLineStringLiteral): variables.\(identifier(name))"
            }
            return "GraphQLResponseDecodingContext(directiveVariables: [\(entries.joined(separator: ", "))])"
        }
        let indentation = configuration.output.indentation.string
        var lines = [
            "GraphQLResponseDecodingContext(directiveVariables: {",
            "\(indentation)var directiveVariables: [\(types[.string]): \(types[.bool])] = [:]",
        ]
        for variable in directiveVariables {
            let name = variable.variable.name.value
            let key = SwiftSource(value: name).singleLineStringLiteral
            let value = "variables.\(identifier(name))"
            switch variable.type.typeName {
            case .name("Boolean"):
                if let defaultValue = variable.defaultValue {
                    lines.append("\(indentation)switch \(value) {")
                    lines.append("\(indentation)case .useDefault: directiveVariables[\(key)] = \(defaultValue.description)")
                    lines.append("\(indentation)case .value(let value): directiveVariables[\(key)] = value")
                    lines.append("\(indentation)}")
                } else {
                    lines.append("\(indentation)directiveVariables[\(key)] = \(value)")
                }
            case .optional(.name("Boolean")):
                lines.append("\(indentation)switch \(value) {")
                if case .boolean(let defaultValue)? = variable.defaultValue {
                    lines.append("\(indentation)case .none: directiveVariables[\(key)] = \(defaultValue.value)")
                } else {
                    lines.append("\(indentation)case .none: break")
                }
                lines.append("\(indentation)case .some(.null): break")
                lines.append("\(indentation)case .some(.value(let value)): directiveVariables[\(key)] = value")
                lines.append("\(indentation)}")
            default: break
            }
        }
        lines.append("\(indentation)return directiveVariables")
        lines.append("}())")
        return lines.joined(separator: "\n")
    }

    private func addVariablesProperty(to operationStruct: inout SwiftStructBuilder) {
        let variableDefinitions = operation.ast.variableDefinitions ?? []
        guard !variableDefinitions.isEmpty else {
            operationStruct.addProperty(
                description: nil,
                deprecation: nil,
                isPublic: isPublic,
                isStatic: false,
                immutable: true,
                name: "variables",
                value: .assigned(
                    "nil",
                    type: "\(types[.never])?"
                )
            )
            return
        }
        operationStruct.addProperty(
            description: nil,
            deprecation: nil,
            isPublic: isPublic,
            isStatic: false,
            immutable: configuration.output.documents.operations.immutableVariables,
            name: "variables",
            value: .unassigned(
                type: SwiftTypeIdentifier.variables.source,
                initialized: .flattened(
                    variableDefinitions.map { variableDefinition in
                        .init(
                            name: variableDefinition.variable.name.value,
                            type: variableDefinition.typeName(using: types),
                            description: variableDefinition.description?.value,
                            defaultValue: variableDefinition.type.typeName.inputDefaultValue(
                                variableDefinition.defaultValue?.description
                            )
                        )
                    },
                    indentation: configuration.output.indentation
                )
            )
        )
    }

    private func addVariablesStruct(to operationStruct: inout SwiftStructBuilder) {
        let variableDefinitions = operation.ast.variableDefinitions ?? []
        guard !variableDefinitions.isEmpty else { return }
        var variablesStruct = SwiftStructBuilder(
            description: nil,
            isPublic: isPublic,
            name: SwiftTypeIdentifier.variables.source,
            conformances: configuration.output.documents.operations.variables.conformances
                .map(types.conformance)
        )
        for variableDefinition in variableDefinitions {
            variablesStruct.addProperty(
                description: variableDefinition.description?.value,
                deprecation: nil,
                isPublic: isPublic,
                isStatic: false,
                immutable: configuration.output.documents.operations.variables.immutable,
                name: variableDefinition.variable.name.value,
                value: .unassigned(type: variableDefinition.typeName(using: types), initialized: nil)
            )
        }
        operationStruct.addNestedType(variablesStruct)
    }

    private func addDataStruct(to operationStruct: inout SwiftStructBuilder) throws {
        var structBuilder = SwiftStructBuilder(
            description: nil,
            isPublic: isPublic,
            name: SwiftTypeIdentifier.data.source,
            conformances: configuration.output.documents.operations.responseData.conformances
                .map(types.conformance)
        )
        do {
            try structBuilder.addSelectionSet(
                resolvedOperation.resolvedSelectionSet,
                immutable: configuration.output.documents.operations.responseData.immutable,
                isPublic: isPublic,
                conformances: OrderedSet(configuration.output.documents.operations.responseData.conformances),
                configuration: configuration
            )
        } catch let error as SelectionSetError {
            throw error.diagnostic(in: document, definition: "operation '\(operation.ast.name?.value ?? "")'")
        }
        operationStruct.addNestedType(structBuilder)
    }
}

extension GraphQLAST.VariableDefinition {
    fileprivate func typeName(using types: SwiftTypeNames) -> String {
        type.typeName.inputTypeName(using: types, hasDefaultValue: defaultValue != nil)
    }
}
