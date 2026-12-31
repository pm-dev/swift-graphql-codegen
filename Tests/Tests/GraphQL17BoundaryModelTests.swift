import Testing
@testable import GraphQLCodegen

struct GraphQL17BoundaryModelTests {
    @Test
    func executableDescriptionsDoNotChangeCanonicalText() throws {
        let graphQLJS = try GraphQLJS()
        let described = #"""
        "Operation documentation."
        query Viewer(
          "Variable documentation."
          $id: ID!
        ) {
          viewer(id: $id) { name }
        }

        "Fragment documentation."
        fragment ViewerFields on Viewer { name }
        """#
        let undescribed = """
        query Viewer($id: ID!) { viewer(id: $id) { name } }
        fragment ViewerFields on Viewer { name }
        """

        #expect(try graphQLJS.canonicalize(described) == graphQLJS.canonicalize(undescribed))
    }
}
