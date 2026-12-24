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
    private var extensionMembers: [String] = []
    private var contents: [String] = []
    private var nestedTypes: [SwiftTypeBuilder] = []

    var deprecationSuppression: String? {
        hasDeprecatedMembers ? Self.ignoreDeprecations : nil
    }

    init(
        description: String?,
        isPublic: Bool,
        type: String,
        name: String,
        conformances: [String],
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

    mutating func addNestedType(_ builder: SwiftTypeBuilder) {
        nestedTypes.append(builder)
    }

    mutating func addExtensionMember(_ lines: [String]) {
        if !extensionMembers.isEmpty { extensionMembers.append("") }
        extensionMembers += lines
    }

    func extensions(prefix: String, configuration: Configuration) -> [String] {
        let path = prefix + name
        let indent = configuration.output.indentation.string
        var lines: [String] = []
        if !extensionMembers.isEmpty {
            lines.append("extension \(path) {")
            lines += extensionMembers.map { $0.isEmpty ? "" : indent + $0 }
            lines += ["}", ""]
        }
        for nested in nestedTypes {
            lines += nested.extensions(prefix: path + ".", configuration: configuration)
        }
        return lines
    }

    mutating func addPropertyInitializerArguments(
        _ lines: [String],
        name: String? = nil,
        description: String? = nil,
    ) {
        propertyInitializer.arguments.append(contentsOf: lines)
        if let name, let description, !description.isEmpty {
            propertyInitializer.parameterDocumentation.append(
                Initializer.ParameterDocumentation(
                    name: name,
                    description: description,
                ),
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
            "@available(*, deprecated, message: \(SwiftSource(value: deprecationReason).singleLineStringLiteral))",
        )
    }

    mutating func addLine(_ line: String) {
        contents.append(line)
    }

    mutating func addEmptyLine() {
        contents.append("")
    }

    func build(configuration: Configuration) -> [String] {
        var lines: [String] = []
        append(to: &lines, prefix: "", indentation: configuration.output.indentation.string)
        return lines
    }

    private func append(to lines: inout [String], prefix: String, indentation: String) {
        func appendLines(_ contents: [String], prefix: String) {
            for line in contents {
                lines.append(line.isEmpty ? "" : prefix + line)
            }
        }

        let memberPrefix = prefix + indentation
        appendLines(declaration, prefix: prefix)
        appendLines(contents, prefix: memberPrefix)
        appendLines(buildInitializer(propertyInitializer, indentation: indentation), prefix: prefix)
        for nested in nestedTypes {
            lines.append("")
            nested.append(to: &lines, prefix: memberPrefix, indentation: indentation)
        }
        lines.append(prefix + "}")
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
