extension Configuration.Output.Schema.Scalars {
    /// The Swift type and optional module used to represent a GraphQL scalar.
    public struct Scalar: Sendable {
        /// Creates a Swift type mapping for a GraphQL scalar.
        ///
        /// - Parameters:
        ///   - typeName: The mapped Swift type. Use `Swift.Double` without a module to disambiguate
        ///     a pass-through scalar named `Double`. A generated typealias must remain visible.
        ///   - module: The module to import into the generated `Schema.swift` file.
        public static func scalar(typeName: String, module: Module? = nil) -> Scalar {
            Scalar(typeName: typeName, module: module)
        }

        public var typeName: String
        public var module: Module?

        func module(for name: String) -> Module? {
            if let module { return module }
            // Preserve the existing schema aliases for Foundation types such as URL.
            guard typeName == name, StandardLibraryType(rawValue: name)?.module == "Foundation" else { return nil }
            return .module(name: "Foundation")
        }

        func aliasTarget(for name: String) -> String {
            guard let module = module(for: name), module.prefix || typeName == name else { return typeName }
            return "\(module.name)::\(typeName)"
        }

        func passThroughType(named name: String) -> String? {
            if let module = module(for: name) {
                guard module.name == "Swift", typeName == name else { return nil }
                return module.prefix ? "Swift::\(name)" : name
            }
            guard typeName[...].withoutSwiftModulePrefix == name else { return nil }
            return typeName == name ? name : "Swift::\(name)"
        }
    }
}
