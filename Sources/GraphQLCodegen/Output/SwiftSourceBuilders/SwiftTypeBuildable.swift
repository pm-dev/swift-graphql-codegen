enum ExtensionSection: String, CaseIterable {
    case projections = "Fragment projections"
    case access = "Property access"
    case coding = "Codable"
}

protocol SwiftTypeBuildable {
    func extensions(in section: ExtensionSection, prefix: String, configuration: Configuration) -> [String]
    func build(configuration: Configuration) -> [String]
}

extension SwiftTypeBuildable {
    func extensions(in _: ExtensionSection, prefix _: String, configuration _: Configuration) -> [String] { [] }
}
