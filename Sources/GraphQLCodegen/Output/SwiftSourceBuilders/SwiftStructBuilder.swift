struct SwiftStructBuilder: SwiftTypeBuildable {
    enum PropertyValue {
        case unassigned(type: String)
        case initialized(type: String, defaultValue: String?)
        case assigned(String, type: String?)
        case computed(String, type: String)
    }

    private(set) var builder: SwiftTypeBuilder

    init(
        description: String?,
        isPublic: Bool,
        name: String,
        conformances: [String],
    ) {
        self.builder = SwiftTypeBuilder(
            description: description,
            isPublic: isPublic,
            type: "struct",
            name: identifier(name),
            conformances: conformances,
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
        immutable: Bool = true,
        name: String,
        value: PropertyValue,
        separated: Bool = true,
    ) {
        if separated { builder.addEmptyLine() }
        let creator =
            switch value {
            case .computed: "var"
            case .assigned, .unassigned, .initialized: immutable ? "let" : "var"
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
        case .unassigned(let type):
            builder.addLine("\(declarationLine): \(type)")
        case .initialized(let type, let defaultValue):
            builder.addLine("\(declarationLine): \(type)")
            addInitializerParameter(name: name, type: type, defaultValue: defaultValue)
            addInitializerBody(["self.\(safeName) = \(safeName)"])
        }
    }

    mutating func addInitializerParameter(name: String, type: String, defaultValue: String?, description: String? = nil) {
        builder.addPropertyInitializerArguments(
            "\(identifier(name)): \(type)".addingDefaultValue(defaultValue),
            name: name,
            description: description,
        )
    }

    mutating func addInitializerBody(_ lines: [String]) {
        builder.addPropertyInitializerBody(lines)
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
