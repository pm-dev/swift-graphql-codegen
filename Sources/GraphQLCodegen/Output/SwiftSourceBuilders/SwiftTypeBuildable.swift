protocol SwiftTypeBuildable {
    func extensions(prefix: String, configuration: Configuration) -> [String]
    func build(configuration: Configuration) -> [String]
}

extension SwiftTypeBuildable {
    func extensions(prefix _: String, configuration _: Configuration) -> [String] { [] }
}
