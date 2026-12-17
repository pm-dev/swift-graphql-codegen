extension Configuration.Output.Schema.Scalars {
    /// The Swift type and optional module used to represent a GraphQL scalar.
    public struct Scalar: Sendable {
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

        func passesThroughSwiftType(named name: String) -> Bool {
            if let module {
                return module.name == "Swift" && typeName == name
            }
            if typeName == name {
                return StandardLibraryType(rawValue: name)?.module != "Foundation"
            }
            return typeName[...].withoutSwiftModulePrefix == name
        }

        func qualifiedTypeName(for scalarName: String, using types: SwiftTypeNames) -> String {
            if let module {
                let isStandardType = module.name == "Swift" || module.name == "Foundation"
                guard module.prefix || (isStandardType && types.isShadowed(typeName)) else { return typeName }
                return types.qualifiedName(typeName, in: module.name)
            }

            guard let type = StandardLibraryType(rawValue: typeName) else { return typeName }
            if typeName == scalarName { return types[type] }

            // Only infer Swift's native scalar types. Other names can refer to fragments such as Error.
            switch type {
            case .bool, .double, .int, .int32, .string:
                let target = SwiftTypeIdentifier(swiftName: typeName)
                return types.schemaTypeNames.contains(target) ? typeName : types[type]
            default: return typeName
            }
        }
    }
}
