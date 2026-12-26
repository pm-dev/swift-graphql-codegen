struct SwiftEnumBuilder: SwiftTypeBuildable {
    private var builder: SwiftTypeBuilder
    private var iterableCases: [String]?

    init(
        description: String?,
        isPublic: Bool,
        name: String,
        conformances: [String],
        generateAllCases: Bool = false,
    ) {
        self.builder = SwiftTypeBuilder(
            description: description,
            isPublic: isPublic,
            type: "enum",
            name: identifier(name),
            conformances: conformances,
        )
        if generateAllCases {
            self.iterableCases = []
        }
    }

    func build(configuration: Configuration) -> [String] {
        var builder = builder
        if let iterableCases {
            let accessLevel = builder.isPublic ? "public " : ""
            builder.addEmptyLine()
            if let suppression = builder.deprecationSuppression {
                builder.addLine(suppression)
            }
            builder.addLine("\(accessLevel)static var allCases: [Self] { [\(iterableCases.joined(separator: ", "))] }")
        }
        return builder.build(configuration: configuration)
    }

    mutating func addCase(
        description: String?,
        deprecation: Deprecation?,
        name: String,
        rawValue: String? = nil,
    ) {
        if let description {
            builder.addComment(description)
        }
        if let deprecation {
            builder.addDeprecation(deprecation.reason)
        }
        let caseName = identifier(name)
        iterableCases?.append(".\(caseName)")
        var declaration = "case \(caseName)"
        if let rawValue {
            declaration.append(" = \(SwiftSource(value: rawValue).singleLineStringLiteral)")
        }
        builder.addLine(declaration)
    }
}
