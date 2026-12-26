struct SchemaEnumBuilder: SwiftTypeBuildable {
    let `enum`: Schema.Enum

    /// Swift cannot synthesize CaseIterable when a case has an @available attribute.
    func requiresExplicitAllCases(in output: Configuration.Output) -> Bool {
        let isCaseIterable = output.schema.enums.conformances.contains { SwiftConformanceName(source: $0).includesCaseIterable }
        return isCaseIterable && `enum`.ast.enumValues.contains { $0.deprecation != nil }
    }

    func build(configuration: Configuration) -> [String] {
        let caseConversion = configuration.output.schema.enums.caseConversion
        var builder = SwiftEnumBuilder(
            description: `enum`.ast.description,
            isPublic: configuration.output.schema.accessLevel == .public,
            name: SwiftTypeIdentifier(swiftName: `enum`.ast.name).source,
            conformances: [configuration.output.typeNames[.string]] + configuration.output.schema.enums.conformances
                .map(configuration.output.typeNames.conformance),
            generateAllCases: requiresExplicitAllCases(in: configuration.output),
        )
        for enumValue in `enum`.ast.enumValues {
            let caseName = caseConversion?.convert(enumValue.name) ?? enumValue.name
            builder.addCase(
                description: enumValue.description,
                deprecation: enumValue.deprecation,
                name: caseName,
                rawValue: caseConversion == nil ? nil : enumValue.name,
            )
        }
        return builder.build(configuration: configuration)
    }
}
