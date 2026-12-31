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

        /// A dotted spelling may start with a type or a module. Only a known module
        /// or an explicit module selector can bypass Swift's local name lookup.
        var unqualifiedRoot: SwiftTypeIdentifier? {
            guard moduleQualification == nil, !typeName.contains("::") else { return nil }
            return SwiftTypeIdentifier(swiftName: String(typeName.prefix { $0 != "." }))
        }

        private var moduleQualification: (module: String, type: String)? {
            if let module, module.prefix { return (module.name, typeName) }
            guard typeName.hasPrefix("Swift.") else { return nil }
            return ("Swift", String(typeName.dropFirst("Swift.".count)))
        }

        func requiresAlias(for name: String) -> Bool {
            typeName != name && !typeName.hasSuffix(".\(name)") && !typeName.hasSuffix("::\(name)")
        }

        func qualifiedTypeName(using types: SwiftTypeNames) -> String {
            guard let qualification = moduleQualification else { return typeName }
            return types.qualifiedName(qualification.type, in: qualification.module)
        }
    }
}
