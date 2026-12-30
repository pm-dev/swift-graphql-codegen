extension Configuration.Output.Schema.Scalars {
    /// The Swift type and optional module used to represent a GraphQL scalar.
    public struct Scalar: Sendable {
        enum Representation {
            case alias
            case swiftType
            case externalType
        }

        /// Creates a Swift type mapping for a GraphQL scalar.
        ///
        /// - Parameters:
        ///   - typeName: The Swift type used to represent this scalar.
        ///   - module: The module to import into the generated `Schema.swift` file.
        public static func scalar(typeName: String, module: Module? = nil) -> Scalar {
            Scalar(typeName: typeName, module: module)
        }

        public var typeName: String
        public var module: Module?

        func representation(for name: String) -> Representation {
            if let module {
                return module.name == "Swift" && typeName == name ? .swiftType : .alias
            }
            guard typeName == name else {
                return typeName[...].withoutSwiftModulePrefix == name ? .swiftType : .alias
            }
            guard let type = StandardLibraryType(rawValue: name) else { return .externalType }
            return type.module == "Swift" ? .swiftType : .alias
        }

        func qualifiedTypeName(for scalarName: String, using types: SwiftTypeNames) -> String {
            guard let module else {
                return typeName == scalarName ? types.qualifiedName(typeName) : typeName
            }
            let isStandardType = module.name == "Swift" || module.name == "Foundation"
            guard module.prefix || (isStandardType && types.isShadowed(typeName)) else { return typeName }
            return types.qualifiedName(typeName, in: module.name)
        }
    }
}
