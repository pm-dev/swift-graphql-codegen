extension Configuration.Output.Schema.Scalars {
    /// The Swift type and optional module used to represent a GraphQL scalar.
    public struct Scalar: Sendable {
        enum Representation {
            case alias
            case qualified
            case unqualified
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

        func representation(for name: String) -> Representation {
            if typeName == name {
                return module?.prefix == true ? .qualified : .unqualified
            }
            return typeName.hasSuffix(".\(name)") || typeName.hasSuffix("::\(name)") ? .qualified : .alias
        }

        func qualifiedTypeName(using types: SwiftTypeNames) -> String {
            if let module, module.prefix {
                return types.qualifiedName(typeName, in: module.name)
            }
            if typeName.hasPrefix("Swift.") {
                return types.qualifiedName(String(typeName.dropFirst("Swift.".count)), in: "Swift")
            }
            return typeName
        }
    }
}
