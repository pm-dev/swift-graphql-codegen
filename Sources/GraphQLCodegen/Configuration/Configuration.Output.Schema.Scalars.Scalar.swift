extension Configuration.Output.Schema.Scalars {
    /// The Swift type and optional module used to represent a GraphQL scalar.
    public struct Scalar: Sendable {
        /// Creates a Swift type mapping for a GraphQL scalar.
        ///
        /// - Parameters:
        ///   - typeName: The Swift type used to represent this scalar. Qualify a shadowed name
        ///     explicitly, for example with `Swift.Double` or a module with `prefix: true`.
        ///   - module: The module to import wherever the mapped type is referenced.
        public static func scalar(typeName: String, module: Module? = nil) -> Scalar {
            Scalar(typeName: typeName, module: module)
        }

        public var typeName: String
        public var module: Module?

        /// A known Foundation type can supply an alias target, but only an explicit
        /// qualification can replace that alias in a scope that hides it.
        var aliasModule: String? {
            if let module { return module.name }
            return StandardLibraryType(rawValue: typeName)?.module == "Foundation" ? "Foundation" : nil
        }

        /// A dotted name can start with a nested type. Only a module selector bypasses local lookup.
        var unqualifiedRoot: SwiftTypeIdentifier? {
            guard !reference().contains("::") else { return nil }
            return SwiftTypeIdentifier(swiftName: String(typeName.prefix { $0 != "." }))
        }

        func reference(forAlias alias: String? = nil) -> String {
            // An alias must qualify its own name even when fields use the bare imported type.
            if let aliasModule, module?.prefix == true || alias == typeName {
                return "\(aliasModule)::\(typeName)"
            }
            if typeName.hasPrefix("Swift.") {
                return "Swift::\(typeName.dropFirst("Swift.".count))"
            }
            return typeName
        }

        /// A dotted spelling can also refer to a nested type such as Profile.Details.
        func importedModule(in imports: [String]) -> String? {
            if let module { return module.name }
            let root = String(typeName.prefix { $0 != "." && $0 != ":" })
            return root != typeName && imports.contains(root) ? root : nil
        }
    }
}
