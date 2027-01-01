import Foundation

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
    private var externalExtensions: [(destination: URL, members: [String])] = []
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

    mutating func addExtensionMember(_ lines: [String], in destination: URL? = nil) {
        if let destination {
            externalExtensions.append((destination, lines))
            return
        }
        if !extensionMembers.isEmpty { extensionMembers.append("") }
        extensionMembers += lines
    }

    func forEachExtension(prefix: String, _ visit: SwiftExtensionVisitor) {
        let path = prefix + name
        if !extensionMembers.isEmpty {
            visit(path, nil, extensionMembers)
        }
        for (destination, members) in externalExtensions {
            visit(path, destination, members)
        }
        for nested in nestedTypes {
            nested.forEachExtension(prefix: path + ".", visit)
        }
    }

    mutating func addPropertyInitializerArguments(
        _ lines: [String],
        name: String,
        description: String? = nil,
    ) {
        propertyInitializer.arguments.append(contentsOf: lines)
        if let description, !description.isEmpty {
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
        let message = SwiftSource(value: deprecationReason).singleLineStringLiteral
        contents.append("@available(*, deprecated, message: \(message))")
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
        let access = isPublic ? "public " : ""
        let declaration = "\(indentation)\(access)init("
        let bodyIndentation = indentation + indentation
        if initializer.arguments.count > 1 {
            lines.append(declaration)
            for (index, argument) in initializer.arguments.enumerated() {
                let comma = index == initializer.arguments.count - 1 ? "" : ","
                lines.append("\(bodyIndentation)\(argument)\(comma)")
            }
            lines.append(indentation + ") {")
        } else {
            let argument = initializer.arguments.first ?? ""
            lines.append("\(declaration)\(argument)) {")
        }
        for line in initializer.body {
            lines.append(bodyIndentation + line)
        }
        lines.append(indentation + "}")
        return lines
    }
}

extension String {
    fileprivate var documentationCommentLines: [String] {
        components(separatedBy: .newlines).map { line in "/// " + line }
    }
}
