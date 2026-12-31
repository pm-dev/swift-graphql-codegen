import Foundation

struct OperationBuilder {
    let context: DocumentContext
    let httpPlan: HTTPGenerationPlan?
    let document: Document
    let resolvedOperation: ResolvedOperation
    let typeName: SwiftTypeIdentifier

    private var configuration: Configuration { context.configuration }

    private var operation: Document.Operation {
        resolvedOperation.operation
    }

    private var types: SwiftTypeNames {
        var types = configuration.output.typeNames
        types.nested.insert(SwiftTypeIdentifier.data.unescaped)
        if operation.ast.variableDefinitions?.isEmpty == false {
            types.nested.insert(SwiftTypeIdentifier.variables.unescaped)
        }
        return types
    }

    private var isPublic: Bool {
        configuration.output.documents.accessLevel == .public
    }

    func buildable() throws -> SwiftTypeBuilder {
        var operationStruct = makeOperationStruct()
        addOperationNameProperty(to: &operationStruct)
        if httpPlan?.includesDocument != false {
            addDocumentProperty(to: &operationStruct)
        }
        if let httpPlan, httpPlan.identifierScope?.kinds.contains(resolvedOperation.kind) == true {
            let identifier = httpPlan.hashesAtRuntime
                ? "computeOperationIdentifier(for: document)"
                : SwiftSource(value: resolvedOperation.identifier).singleLineStringLiteral
            operationStruct.addProperty(
                description: nil,
                deprecation: nil,
                isStatic: true,
                name: "operationIdentifier",
                value: .assigned(identifier, type: nil),
            )
        }
        addVariables(to: &operationStruct)
        addResponseDecodingContextProperty(to: &operationStruct)
        addExtensionsProperty(to: &operationStruct)
        try addDataStruct(to: &operationStruct)
        return operationStruct.builder
    }

    private func makeOperationStruct() -> SwiftStructBuilder {
        var conformances = configuration.output.documents.operations.conformances.map(types.conformance)
        if httpPlan != nil {
            conformances.append(resolvedOperation.kind.protocolName)
        }
        return SwiftStructBuilder(
            description: operation.ast.description?.value,
            isPublic: isPublic,
            name: typeName.source,
            conformances: conformances,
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
            isStatic: true,
            name: "operationName",
            value: .assigned(
                value,
                type: "\(types[.string])?",
            ),
        )
    }

    private func addDocumentProperty(to operationStruct: inout SwiftStructBuilder) {
        operationStruct.addProperty(
            description: nil,
            deprecation: nil,
            isStatic: true,
            name: "document",
            value: .assigned(
                SwiftSource(value: resolvedOperation.documentText).multilineStringLiteral,
                type: nil,
            ),
        )
    }

    private func addExtensionsProperty(to operationStruct: inout SwiftStructBuilder) {
        operationStruct.addProperty(
            description: nil,
            deprecation: nil,
            isStatic: false,
            name: "extensions",
            value: .initialized(type: "[\(types[.string]): AnyEncodable]?", defaultValue: "nil"),
        )
    }

    private func addResponseDecodingContextProperty(to operationStruct: inout SwiftStructBuilder) {
        guard resolvedOperation.requiresResponseDecodingContext else { return }
        let directiveVariables = (operation.ast.variableDefinitions ?? []).filter { definition in
            resolvedOperation.directiveVariableNames.contains(definition.variable.name.value)
        }
        operationStruct.addProperty(
            description: "Effective Boolean variables used to decode conditional selections.",
            deprecation: nil,
            isStatic: false,
            name: "responseDecodingContext",
            value: .computed(
                responseDecodingContextSource(for: directiveVariables),
                type: "GraphQLResponseDecodingContext",
            ),
        )
    }

    private func responseDecodingContextSource(for directiveVariables: [GraphQLAST.VariableDefinition]) -> String {
        var entries: [String] = []
        var assignments: [String] = []
        for variable in directiveVariables {
            let name = variable.variable.name.value
            let key = SwiftSource(value: name).singleLineStringLiteral
            let value = "variables.\(identifier(name))"
            guard let defaultValue = variable.defaultValue else {
                entries.append("\(key): \(value)")
                continue
            }

            assignments.append("values[\(key)] = switch \(value) {")
            if case .optional = variable.type.typeName {
                assignments.append("case .none: \(defaultValue)")
                assignments.append("case .some(.null): nil")
                assignments.append("case .some(.value(let value)): value")
            } else {
                assignments.append("case .useDefault: \(defaultValue)")
                assignments.append("case .value(let value): value")
            }
            assignments.append("}")
        }

        let variables = entries.joined(separator: ", ")
        let literal = entries.isEmpty ? "[:]" : "[\(variables)]"
        if assignments.isEmpty {
            return "GraphQLResponseDecodingContext(directiveVariables: \(literal))"
        }
        let lines = ["var values: [\(types[.string]): \(types[.bool])] = \(literal)"] + assignments
            + ["return .init(directiveVariables: values)"]
        return lines.map { configuration.output.indentation.string + $0 }.joined(separator: "\n")
    }

    private func addVariables(to operationStruct: inout SwiftStructBuilder) {
        let variableDefinitions = operation.ast.variableDefinitions ?? []
        guard !variableDefinitions.isEmpty else {
            operationStruct.addProperty(
                description: nil,
                deprecation: nil,
                isStatic: false,
                name: "variables",
                value: .assigned(
                    "nil",
                    type: "\(types[.never])?",
                ),
            )
            return
        }
        let variablesType = SwiftTypeIdentifier.variables.source
        operationStruct.addProperty(
            description: nil,
            deprecation: nil,
            isStatic: false,
            name: "variables",
            value: .unassigned(type: variablesType),
        )
        var variablesStruct = SwiftStructBuilder(
            description: nil,
            isPublic: isPublic,
            name: variablesType,
            conformances: configuration.output.documents.operations.variables.conformances
                .map(types.conformance),
        )
        var body = ["self.variables = .init("]
        let indentation = configuration.output.indentation.string
        for (index, definition) in variableDefinitions.enumerated() {
            let name = definition.variable.name.value
            let type = definition.typeName(using: types)
            let description = definition.description?.value
            variablesStruct.addProperty(
                description: description,
                deprecation: nil,
                isStatic: false,
                name: name,
                value: .unassigned(type: type),
            )
            let defaultValue = definition.type.typeName.inputDefaultValue(definition.defaultValue)
            let local = operationStruct.addInitializerParameter(
                name: name,
                type: type,
                defaultValue: defaultValue,
                description: description,
            )
            let label = argumentLabel(name)
            let comma = index == variableDefinitions.count - 1 ? "" : ","
            body.append("\(indentation)\(label): \(local)\(comma)")
        }
        body.append(")")
        operationStruct.addInitializerBody(body)
        operationStruct.addNestedType(variablesStruct.builder)
    }

    private func addDataStruct(to operationStruct: inout SwiftStructBuilder) throws {
        var models = ResponseModelBuilder(context: context, file: document.url)
        models.configuration.output.typeNames = types
        let data = try models.build(name: SwiftTypeIdentifier.data.source, selection: resolvedOperation.resolvedSelectionSet)
        operationStruct.addNestedType(data)
    }
}

extension GraphQLAST.VariableDefinition {
    fileprivate func typeName(using types: SwiftTypeNames) -> String {
        type.typeName.inputTypeName(using: types, hasDefaultValue: defaultValue != nil)
    }
}
