/// Type names are guaranteed to be unique
/// https://spec.graphql.org/September2026/#sec-Schema
struct TypeASTCache {
    var scalars: [String: __Schema.__NamedType.Scalar] = [:]
    var objects: [String: __Schema.__NamedType.Object] = [:]
    var interfaces: [String: __Schema.__NamedType.Interface] = [:]
    var unions: [String: __Schema.__NamedType.Union] = [:]
    var enums: [String: __Schema.__NamedType.Enum] = [:]
    var inputObjects: [String: __Schema.__NamedType.InputObject] = [:]

    init(_ schema: __Schema) {
        for type in schema.types {
            switch type {
            case .SCALAR(let scalar): scalars[scalar.name] = scalar
            case .OBJECT(let object): objects[object.name] = object
            case .INTERFACE(let interface): interfaces[interface.name] = interface
            case .UNION(let union): unions[union.name] = union
            case .ENUM(let `enum`): enums[`enum`.name] = `enum`
            case .INPUT_OBJECT(let inputObject): inputObjects[inputObject.name] = inputObject
            }
        }
    }

    func inheritedInterfaces(_ directInterfaces: [__Schema.__TypeRef.Interface]) -> Set<String> {
        var inherited: Set<String> = []
        var remaining = directInterfaces.map(\.name)
        while let name = remaining.popLast() {
            guard inherited.insert(name).inserted,
                  let interface = interfaces[name]
            else {
                continue
            }
            remaining.append(contentsOf: interface.interfaces.map(\.name))
        }
        return inherited
    }
}
