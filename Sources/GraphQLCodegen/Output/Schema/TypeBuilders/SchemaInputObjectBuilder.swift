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
        let types = configuration.output.typeNames
        let accessLevel = isPublic ? "public " : ""
        let indentation = configuration.output.indentation.string
        var builder = SwiftTypeBuilder(
            description: inputObject.ast.description,
            isPublic: isPublic,
            type: "enum",
            name: SwiftTypeIdentifier(swiftName: inputObject.ast.name).source,
            conformances: configuration.output.schema.inputObjects.conformances.map(configuration.output.typeNames.conformance),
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
            let typeName = inputField.type.typeName.required.inputTypeName(using: types, hasDefaultValue: false)
            builder.addLine("\(indirect)case \(identifier(inputField.name))(\(typeName))")
        }

        let conformances = configuration.output.schema.inputObjects.conformances.map { SwiftConformanceName(source: $0) }
        let decodes = conformances.contains(where: { $0.includesDecodable })
        if decodes {
            addDecodableInitializer(
                to: &builder,
                accessLevel: accessLevel,
                indentation: indentation,
                types: types,
            )
        }

        // Custom protocols can inherit Encodable. Only omit the GraphQL encoder for decode-only inputs.
        if !decodes || conformances.contains(where: { $0.includesEncodable }) {
            builder.addEmptyLine()
            builder.addLine("\(accessLevel)func encode(to encoder: \(types[.encoder])) throws {")
            builder.addLine("\(indentation)var container = encoder.container(keyedBy: __CodingKeys.self)")
            builder.addLine("\(indentation)switch self {")
            for inputField in inputObject.ast.inputFields {
                let caseName = identifier(inputField.name)
                builder.addLine("\(indentation)case .\(caseName)(let value):")
                builder.addLine("\(indentation)\(indentation)try container.encode(value, forKey: .\(caseName))")
            }
            builder.addLine("\(indentation)}")
            builder.addLine("}")
        }

        builder.addEmptyLine()
        builder.addLine("private enum __CodingKeys: \(types[.string]), \(types[.codingKey]) {")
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
        types: SwiftTypeNames,
    ) {
        builder.addEmptyLine()
        if let suppression = builder.deprecationSuppression {
            builder.addLine(suppression)
        }
        builder.addLine("\(accessLevel)init(from decoder: \(types[.decoder])) throws {")
        // Enum coding keys discard unknown fields before allKeys can count them.
        builder.addLine("\(indentation)struct __InputKey: \(types[.codingKey]) {")
        builder.addLine("\(indentation)\(indentation)let stringValue: \(types[.string])")
        builder.addLine("\(indentation)\(indentation)let intValue: \(types[.int])? = nil")
        builder.addLine("\(indentation)\(indentation)init(stringValue: \(types[.string])) { self.stringValue = stringValue }")
        builder.addLine("\(indentation)\(indentation)init?(intValue: \(types[.int])) { return nil }")
        builder.addLine("\(indentation)}")
        builder.addLine("\(indentation)let container = try decoder.container(keyedBy: __InputKey.self)")
        builder.addLine("\(indentation)let keys = container.allKeys")
        builder.addLine("\(indentation)guard keys.count == 1, let key = keys.first,")
        builder.addLine("\(indentation)      let field = __CodingKeys(rawValue: key.stringValue) else {")
        builder.addLine("\(indentation)\(indentation)throw \(types[.decodingError]).dataCorrupted(")
        builder.addLine("\(indentation)\(indentation)\(indentation)\(types[.decodingError]).Context(")
        let contextIndentation = String(repeating: indentation, count: 4)
        let message = SwiftSource(value: "Expected exactly one field for \(inputObject.ast.name).")
        builder.addLine("\(contextIndentation)codingPath: decoder.codingPath,")
        builder.addLine("\(contextIndentation)debugDescription: \(message.singleLineStringLiteral)")
        builder.addLine("\(indentation)\(indentation)\(indentation))")
        builder.addLine("\(indentation)\(indentation))")
        builder.addLine("\(indentation)}")
        builder.addLine("\(indentation)switch field {")
        for inputField in inputObject.ast.inputFields {
            let typeName = inputField.type.typeName.required.inputTypeName(using: types, hasDefaultValue: false)
            let caseName = identifier(inputField.name)
            builder.addLine("\(indentation)case .\(caseName):")
            builder.addLine(
                "\(indentation)\(indentation)self = .\(caseName)(" +
                    "try container.decode(\(typeName).self, forKey: key))",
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
            conformances: configuration.output.schema.inputObjects.conformances.map(configuration.output.typeNames.conformance),
        )
        for inputField in inputObject.ast.inputFields {
            let type = inputField.type.typeName
            let typeName = type.inputTypeName(
                using: configuration.output.typeNames,
                hasDefaultValue: inputField.defaultValue != nil,
            )
            let defaultValue = type.inputDefaultValue(inputField.defaultValue)
            builder.addProperty(
                description: inputField.description,
                deprecation: inputField.deprecation,
                isStatic: false,
                immutable: configuration.output.schema.inputObjects.immutable,
                name: inputField.name,
                value: .initialized(type: typeName, defaultValue: defaultValue),
            )
        }
        if inputObject.ast.inputFields.isEmpty {
            builder.addEmptyInitializer()
        }
        return builder.build(configuration: configuration)
    }
}
