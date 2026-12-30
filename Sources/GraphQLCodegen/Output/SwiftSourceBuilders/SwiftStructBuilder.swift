import Foundation

struct SwiftStructBuilder {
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
        let access = builder.isPublic ? "public " : ""
        var declarationLine = "\(access)\(isStatic ? "static " : "")\(creator) \(safeName)"
        switch value {
        case .computed(let value, type: let type):
            if value.contains("\n") {
                builder.addLine("\(declarationLine): \(type) {")
                for line in value.components(separatedBy: "\n") { builder.addLine(line) }
                builder.addLine("}")
            } else {
                builder.addLine("\(declarationLine): \(type) { \(value) }")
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

    mutating func addEmptyInitializer() {
        guard builder.isPublic else { return }
        builder.addLine("public init() {}")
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

    mutating func addStorageProperty(_ name: String, type: String, isFileprivate: Bool = false) {
        let access = isFileprivate ? "fileprivate " : ""
        builder.addLine("\(access)let \(identifier(name)): \(type)")
    }

    mutating func addProjections(_ projections: [[String]]) {
        guard !projections.isEmpty else { return }
        builder.addEmptyLine()
        for lines in projections {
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

    mutating func addExtensionMember(_ lines: [String], in destination: URL? = nil) {
        builder.addExtensionMember(lines, in: destination)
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
    fileprivate func addingDefaultValue(_ defaultValue: String?) -> [String] {
        guard let defaultValue else { return [self] }
        return "\(self) = \(defaultValue)".components(separatedBy: "\n")
    }
}
