extension Configuration.Output.Schema.Scalars {
    /// The Swift type and optional module used to represent a GraphQL scalar.
    public struct Scalar: Sendable {
        enum Alias {
            case required
            /// Expose the imported type under its schema name when that name is available.
            case optional
            case none
        }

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

        /// A dotted name can start with a nested type. Only a module selector bypasses local lookup.
        var unqualifiedRoot: SwiftTypeIdentifier? {
            guard !reference().contains("::") else { return nil }
            return SwiftTypeIdentifier(swiftName: String(typeName.prefix { $0 != "." }))
        }

        func reference(forAlias alias: String? = nil) -> String {
            // An alias must qualify its own name even when fields use the bare imported type.
            if let module, module.prefix || alias == typeName {
                return "\(module.name)::\(typeName)"
            }
            if typeName.hasPrefix("Swift.") {
                return "Swift::\(typeName.dropFirst("Swift.".count))"
            }
            return typeName
        }

        func alias(for name: String) -> Alias {
            if typeName == name {
                guard let module, module.name != "Swift" else { return .none }
                return .optional
            }
            if typeName[...].withoutSwiftModulePrefix == name { return .none }
            return typeName.hasSuffix(".\(name)") || typeName.hasSuffix("::\(name)") ? .optional : .required
        }
    }
}
