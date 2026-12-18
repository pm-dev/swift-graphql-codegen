struct SwiftTypeBuilder: SwiftTypeBuildable {
    private struct Initializer {
        struct ParameterDocumentation {
            let name: String
            let description: String
        }

        var arguments: [String] = []
        var body: [String] = []
        var parameterDocumentation: [ParameterDocumentation] = []
    }

    static let ignoreDeprecations = "@diagnose(DeprecatedDeclaration, as: ignored)"

    let isPublic: Bool

    private let declaration: [String]
    private var hasDeprecatedMembers = false
    private var propertyInitializer = Initializer()
    private let name: String
    private var members: [ExtensionSection: [[String]]] = [:]
    private var contents: [String] = []
    private var nestedTypes: [SwiftTypeBuildable] = []

    var deprecationSuppression: String? {
        hasDeprecatedMembers ? Self.ignoreDeprecations : nil
    }

    init(
        description: String?,
        isPublic: Bool,
        type: String,
        name: String,
        conformances: [String]
    ) {
        var lines: [String] = []
        if let description {
            lines.append(contentsOf: description.documentationCommentLines)
        }
        var line = "\(isPublic ? "public " : "")\(type) \(name)"
        if !conformances.isEmpty {
            line.append(": " + conformances.joined(separator: ", "))
        }
        line.append(" {")
        lines.append(line)
        self.name = name
        self.declaration = lines
        self.isPublic = isPublic
    }

    mutating func addNestedType(_ builder: SwiftTypeBuildable) {
        nestedTypes.append(builder)
    }

    mutating func addExtensionMember(_ lines: [String], in section: ExtensionSection) {
        members[section, default: []].append(lines)
    }

    func extensions(in section: ExtensionSection, prefix: String, configuration: Configuration) -> [String] {
        let path = prefix + name
        let indent = configuration.output.indentation.string
        var lines: [String] = []
        if let group = members[section] {
            lines.append("extension \(path) {")
            for member in group {
                if lines.count > 1 { lines.append("") }
                lines += member.map { $0.isEmpty ? "" : indent + $0 }
            }
            lines += ["}", ""]
        }
        for nested in nestedTypes {
            lines += nested.extensions(in: section, prefix: path + ".", configuration: configuration)
        }
        return lines
    }

    mutating func addPropertyInitializerArguments(
        _ lines: [String],
        name: String? = nil,
        description: String? = nil
    ) {
        propertyInitializer.arguments.append(contentsOf: lines)
        if let name, let description, !description.isEmpty {
            propertyInitializer.parameterDocumentation.append(
                Initializer.ParameterDocumentation(
                    name: name,
                    description: description
                )
            )
        }
    }

    mutating func addPropertyInitializerBody(_ lines: [String]) {
        propertyInitializer.body.append(contentsOf: lines)
    }

    mutating func addComment(_ comment: String) {
        contents.append(contentsOf: comment.documentationCommentLines)
    }

    mutating func addDeprecation(_ deprecationReason: String) {
        hasDeprecatedMembers = true
        contents.append(
            "@available(*, deprecated, message: \(SwiftSource(value: deprecationReason).singleLineStringLiteral))"
        )
    }

    mutating func addLine(_ line: String) {
        contents.append(line)
    }

    mutating func addEmptyLine() {
        contents.append("")
    }

    func build(configuration: Configuration) -> [String] {
        let indentation = configuration.output.indentation.string
        var lines = declaration
        lines.append(contentsOf: contents.map { $0.isEmpty ? "" : indentation + $0 })
        lines.append(contentsOf: buildInitializer(propertyInitializer, indentation: indentation))
        for nested in nestedTypes {
            lines.append("")
            lines.append(
                contentsOf: nested.build(configuration: configuration).map {
                    $0.isEmpty ? "" : indentation + $0
                }
            )
        }
        lines.append("}")
        return lines
    }

    private func buildInitializer(_ initializer: Initializer, indentation: String) -> [String] {
        guard !initializer.body.isEmpty else { return [] }
        var lines = [""]
        if !initializer.parameterDocumentation.isEmpty {
            lines.append(indentation + "/// - Parameters:")
            for parameter in initializer.parameterDocumentation {
                let descriptionLines = parameter.description.components(separatedBy: .newlines)
                for (index, descriptionLine) in descriptionLines.enumerated() {
                    if index == 0 {
                        lines.append(indentation + "///   - \(identifier(parameter.name)): \(descriptionLine)")
                    } else {
                        lines.append(indentation + "///     \(descriptionLine)")
                    }
                }
            }
        }
        if let deprecationSuppression {
            lines.append(indentation + deprecationSuppression)
        }
        if initializer.arguments.count > 1 {
            lines.append(indentation + (isPublic ? "public " : "") + "init(")
            for (idx, line) in initializer.arguments.enumerated() {
                let isLast = idx == initializer.arguments.count - 1
                lines.append(indentation + indentation + line + (isLast ? "" : ","))
            }
            lines.append(indentation + ") {")
        } else {
            var line = indentation
            if isPublic {
                line.append("public ")
            }
            line.append("init(")
            if let argumentLine = initializer.arguments.first {
                line.append(argumentLine)
            }
            line.append(") ")
            line.append("{")
            lines.append(line)
        }
        lines.append(contentsOf: initializer.body.map { indentation + indentation + $0 })
        lines.append(indentation + "}")
        return lines
    }
}

extension String {
    fileprivate var documentationCommentLines: [String] {
        components(separatedBy: .newlines).map { line in "/// " + line }
    }
}
