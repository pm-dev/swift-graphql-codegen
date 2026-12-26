struct SwiftStructBuilder: SwiftTypeBuildable {
    enum PropertyValue {
        case unassigned(type: String, initialized: Initialized? = nil)
        case assigned(String, type: String?)
        case computed(String, type: String)

        enum Initialized {
            case direct(defaultValue: String?)
            case flattened([InitializerArgument], indentation: Configuration.Output.Indentation)

            struct InitializerArgument {
                let name: String
                let type: String
                let description: String?
                let defaultValue: String?
            }
        }
    }

    private(set) var builder: SwiftTypeBuilder

    init(
        description: String?,
        isPublic: Bool,
        name: String,
        conformances: [String]
    ) {
        self.builder = SwiftTypeBuilder(
            description: description,
            isPublic: isPublic,
            type: "struct",
            name: identifier(name),
            conformances: conformances
        )
    }

    func build(configuration: Configuration) -> [String] {
        builder.build(configuration: configuration)
    }

    mutating func addProperty(
        description: String?,
        deprecation: Deprecation?,
        isPublic: Bool,
        isStatic: Bool,
        immutable: Bool,
        name: String,
        value: PropertyValue,
        separated: Bool = true
    ) {
        if separated { builder.addEmptyLine() }
        let creator =
            switch value {
            case .computed: "var"
            case .assigned, .unassigned: immutable ? "let" : "var"
            }
        let safeName = identifier(name)
        if let description, !description.isEmpty {
            builder.addComment(description)
        }
        if let deprecation {
            builder.addDeprecation(deprecation.reason)
        }
        var declarationLine = "\(isPublic ? "public " : "")\(isStatic ? "static " : "")\(creator) \(safeName)"
        switch value {
        case .computed(let value, type: let type):
            declarationLine.append(": \(type)")
            for line in declarationLine.addingDefaultValue(value, isComputed: true) {
                builder.addLine(line)
            }
        case .assigned(let value, let type):
            if let type {
                declarationLine.append(": \(type)")
            }
            for line in declarationLine.addingDefaultValue(value) {
                builder.addLine(line)
            }
        case .unassigned(let type, let initialized):
            builder.addLine("\(declarationLine): \(type)")
            switch initialized {
            case .direct(let defaultValue):
                builder.addPropertyInitializerArguments("\(safeName): \(type)".addingDefaultValue(defaultValue))
                builder.addPropertyInitializerBody(["self.\(safeName) = \(safeName)"])
            case .flattened(let initializerArguments, let indentation):
                for argument in initializerArguments {
                    builder.addPropertyInitializerArguments(
                        "\(identifier(argument.name)): \(argument.type)".addingDefaultValue(argument.defaultValue),
                        name: argument.name,
                        description: argument.description
                    )
                }
                let constructor = initializerArguments.contains { $0.name == type } ? ".init" : type
                var assignmentLines = ["self.\(safeName) = \(constructor)("]
                for (idx, argument) in initializerArguments.enumerated() {
                    let safeArgumentName = identifier(argument.name)
                    var ln = "\(indentation.string)\(safeArgumentName): \(safeArgumentName)"
                    let isLast = idx == initializerArguments.count - 1
                    if !isLast {
                        ln.append(",")
                    }
                    assignmentLines.append(ln)
                }
                assignmentLines.append(")")
                builder.addPropertyInitializerBody(assignmentLines)
            case .none: break
            }
        }
    }

    mutating func addComputedProperties(_ properties: [[String]]) {
        guard !properties.isEmpty else { return }
        builder.addEmptyLine()
        for lines in properties {
            for line in lines { builder.addLine(line) }
        }
    }

    mutating func addTypealias(_ name: String, for target: String) {
        let access = builder.isPublic ? "public " : ""
        builder.addLine("\(access)typealias \(name) = \(target)")
    }

    mutating func addNestedType(_ type: SwiftTypeBuilder) {
        builder.addNestedType(type)
    }

    func extensions(prefix: String, configuration: Configuration) -> [String] {
        builder.extensions(prefix: prefix, configuration: configuration)
    }

    mutating func addExtensionMember(_ lines: [String]) {
        builder.addExtensionMember(lines)
    }

    mutating func addDecoder(_ body: [String], decoderType: String, indentation: String) {
        let access = builder.isPublic ? "public " : ""
        var lines = [String]()
        if let suppression = builder.deprecationSuppression { lines.append(suppression) }
        lines.append("\(access)init(from decoder: \(decoderType)) throws {")
        lines += body.map { indentation + $0 }
        lines.append("}")
        addExtensionMember(lines)
    }
}

extension String {
    fileprivate func addingDefaultValue(_ defaultValue: String?, isComputed: Bool = false) -> [String] {
        guard let defaultValue else { return [self] }
        var lines: [String] = []
        let allLines = defaultValue.components(separatedBy: "\n")
        for (idx, ln) in allLines.enumerated() {
            let line: String =
                if idx == 0 {
                    "\(self) \(isComputed ? "{" : "=") \(ln)"
                } else {
                    ln
                }
            if isComputed, idx == allLines.count - 1 {
                if allLines.count <= 1 {
                    lines.append(line + " }")
                } else {
                    lines.append(line)
                    lines.append("}")
                }
            } else {
                lines.append(line)
            }
        }
        return lines
    }
}
