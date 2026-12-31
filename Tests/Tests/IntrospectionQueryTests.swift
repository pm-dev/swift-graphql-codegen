import Testing
@testable import GraphQLCodegen

struct IntrospectionQueryTests {
    @Test
    func requestsOneOfAndDeprecatedSchemaMembers() throws {
        let query = try GraphQLJS().introspectionQuery()

        #expect(query.contains("isOneOf"))
        #expect(query.contains("isDeprecated deprecationReason"))
        #expect(query.contains("directives(includeDeprecated:true)"))
        #expect(query.contains("fields(includeDeprecated:true)"))
        #expect(query.contains("args(includeDeprecated:true)"))
        #expect(query.contains("inputFields(includeDeprecated:true)"))
        #expect(query.contains("enumValues(includeDeprecated:true)"))
    }
}
