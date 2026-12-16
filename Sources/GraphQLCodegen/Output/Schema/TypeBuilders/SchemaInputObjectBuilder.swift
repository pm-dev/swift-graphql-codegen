struct SchemaInputObjectBuilder: SwiftTypeBuildable {
    let inputObject: Schema.InputObject

    func build(configuration: Configuration) -> [String] {
        if inputObject.ast.isOneOf {
            return buildOneOf(configuration: configuration)
        }

        return buildStruct(configuration: configuration)
    }

    private func buildOneOf(configuration: Configuration) -> [String] {
        let isPublic = configuration.output.schema.accessLevel == .public
        let scalars = configuration.output.scalarNames
        let accessLevel = isPublic ? "public " : ""
        let indentation = configuration.output.indentation.string
        var builder = SwiftTypeBuilder(
            description: inputObject.ast.description,
            isPublic: isPublic,
            type: "enum",
            name: SwiftTypeIdentifier(swiftName: inputObject.ast.name).source,
            conformances: configuration.output.schema.inputObjects.conformances
        )
        for inputField in inputObject.ast.inputFields {
            if let description = inputField.description, !description.isEmpty {
                builder.addComment(description)
            }
            if let deprecation = inputField.deprecation {
                builder.addDeprecation(deprecation.reason)
            }
            let indirect = switch inputField.type {
            case .INPUT_OBJECT: "indirect "
            default: ""
            }
            let typeName = inputField.type.typeName.requiredInputTypeName(using: scalars)
            builder.addLine("\(indirect)case \(identifier(inputField.name))(\(typeName))")
        }

        let includesDecodable = configuration.output.schema.inputObjects.conformances.contains { conformance in
            SwiftConformanceName(source: conformance).includesDecodable
        }
        if includesDecodable {
            addDecodableInitializer(
                to: &builder,
                accessLevel: accessLevel,
                indentation: indentation,
                scalars: scalars
            )
        }

        builder.addEmptyLine()
        builder.addLine("\(accessLevel)func encode(to encoder: Encoder) throws {")
        builder.addLine("\(indentation)var container = encoder.container(keyedBy: __CodingKeys.self)")
        builder.addLine("\(indentation)switch self {")
        for inputField in inputObject.ast.inputFields {
            let caseName = identifier(inputField.name)
            builder.addLine("\(indentation)case .\(caseName)(let value):")
            builder.addLine("\(indentation)\(indentation)try container.encode(value, forKey: .\(caseName))")
        }
        builder.addLine("\(indentation)}")
        builder.addLine("}")

        builder.addEmptyLine()
        builder.addLine("private enum __CodingKeys: String, CodingKey {")
        for inputField in inputObject.ast.inputFields {
            builder.addLine("\(indentation)case \(identifier(inputField.name))")
        }
        builder.addLine("}")
        return builder.build(configuration: configuration)
    }

    private func addDecodableInitializer(
        to builder: inout SwiftTypeBuilder,
        accessLevel: String,
        indentation: String,
        scalars: SwiftScalarNames
    ) {
        builder.addEmptyLine()
        if let suppression = builder.deprecationSuppression {
            builder.addLine(suppression)
        }
        builder.addLine("\(accessLevel)init(from decoder: Decoder) throws {")
        builder.addLine("\(indentation)let container = try decoder.container(keyedBy: __CodingKeys.self)")
        builder.addLine("\(indentation)let keys = container.allKeys")
        builder.addLine("\(indentation)guard keys.count == 1, let key = keys.first else {")
        builder.addLine("\(indentation)\(indentation)throw DecodingError.dataCorrupted(")
        builder.addLine("\(indentation)\(indentation)\(indentation)DecodingError.Context(")
        builder.addLine("\(indentation)\(indentation)\(indentation)\(indentation)codingPath: decoder.codingPath,")
        builder.addLine(
            "\(indentation)\(indentation)\(indentation)\(indentation)debugDescription: " +
                SwiftSource(value: "Expected exactly one field for \(inputObject.ast.name).").singleLineStringLiteral
        )
        builder.addLine("\(indentation)\(indentation)\(indentation))")
        builder.addLine("\(indentation)\(indentation))")
        builder.addLine("\(indentation)}")
        builder.addLine("\(indentation)switch key {")
        for inputField in inputObject.ast.inputFields {
            let typeName = inputField.type.typeName.requiredInputTypeName(using: scalars)
            let caseName = identifier(inputField.name)
            builder.addLine("\(indentation)case .\(caseName):")
            builder.addLine(
                "\(indentation)\(indentation)self = .\(caseName)(" +
                    "try container.decode(\(typeName).self, forKey: .\(caseName)))"
            )
        }
        builder.addLine("\(indentation)}")
        builder.addLine("}")
    }

    private func buildStruct(configuration: Configuration) -> [String] {
        let isPublic = configuration.output.schema.accessLevel == .public
        var builder = SwiftStructBuilder(
            description: inputObject.ast.description,
            isPublic: isPublic,
            name: SwiftTypeIdentifier(swiftName: inputObject.ast.name).source,
            conformances: configuration.output.schema.inputObjects.conformances
        )
        for inputField in inputObject.ast.inputFields {
            builder.addProperty(
                description: inputField.description,
                deprecation: inputField.deprecation,
                isPublic: isPublic,
                isStatic: false,
                immutable: configuration.output.schema.inputObjects.immutable,
                name: inputField.name,
                value: .unassigned(
                    type: inputField.type.typeName.inputTypeName(
                        using: configuration.output.scalarNames,
                        hasDefaultValue: inputField.defaultValue != nil
                    ),
                    initialized: .direct(defaultValue: inputField.type.typeName.inputDefaultValue(inputField.defaultValue))
                )
            )
        }
        return builder.build(configuration: configuration)
    }
}
