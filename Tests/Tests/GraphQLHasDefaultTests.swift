import Foundation
import Testing
@testable import Fixtures

struct GraphQLHasDefaultTests {
    @Test
    func encodesNonHashableScalarAndOmitsItsDefault() throws {
        struct Scalar: Encodable {
            let id: Int
        }
        struct Variables: Encodable {
            let optional: GraphQLNullable<Scalar>
            let required: GraphQLHasDefault<Scalar>
        }
        let variables = Variables(optional: .value(Scalar(id: 7)), required: .useDefault)
        let data = try JSONEncoder().encode(variables)
        #expect(String(data: data, encoding: .utf8) == #"{"optional":{"id":7}}"#)
    }

    @Test
    func encodesDeprecatedInputUsingItsGraphQLName() throws {
        let data = try JSONEncoder().encode(DefaultsInput(optional: .value(7)))

        #expect(String(data: data, encoding: .utf8) == #"{"optional":7}"#)
    }

    @Test
    func useDefaultOmitsValues() throws {
        let data = try JSONEncoder().encode(DefaultsQuery().variables)
        let json = try #require(String(data: data, encoding: .utf8))

        #expect(json == "{}")
    }

    @Test
    func valueEncodesValues() throws {
        let variables = DefaultsQuery(
            input: .value(DefaultsInput()),
            required: .value(3),
            optional: .null,
            list: .value([.value(5), nil])
        ).variables
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys

        let data = try encoder.encode(variables)
        let json = try #require(String(data: data, encoding: .utf8))

        #expect(json == #"{"input":{},"list":[5,null],"optional":null,"required":3}"#)
    }
}
