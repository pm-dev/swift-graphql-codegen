struct TypeCache {
    var scalars: [String: Schema.Scalar] = [:]
    var objects: [String: Schema.Object] = [:]
    var interfaces: [String: Schema.Interface] = [:]
    var unions: [String: Schema.Union] = [:]
    var enums: [String: Schema.Enum] = [:]
    var inputObjects: [String: Schema.InputObject] = [:]

    init(_ cache: TypeASTCache) {
        func fieldsByName(_ fields: [__Schema.__Field]) -> [String: __Schema.__Field] {
            fields.reduce(into: [:]) { result, field in
                result[field.name] = field
            }
        }

        self.scalars = cache.scalars.mapValues { Schema.Scalar(ast: $0) }
        for (name, ast) in cache.objects {
            objects[name] = Schema.Object(
                ast: ast,
                fields: fieldsByName(ast.fields),
                implements: cache.inheritedInterfaces(ast.interfaces),
            )
        }
        for (name, ast) in cache.interfaces {
            interfaces[name] = Schema.Interface(
                ast: ast,
                fields: fieldsByName(ast.fields),
                implements: cache.inheritedInterfaces(ast.interfaces),
            )
        }
        for (name, ast) in cache.unions {
            unions[name] = Schema.Union(
                ast: ast,
                possibleTypes: Set(ast.possibleTypes.map(\.name)),
            )
        }
        self.enums = cache.enums.mapValues { Schema.Enum(ast: $0) }
        self.inputObjects = cache.inputObjects.mapValues { Schema.InputObject(ast: $0) }
    }
}
