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

    @Test(arguments: [
        "{}",
        #"{"optional":null}"#,
        #"{"input":{"optional":null,"required":4},"list":[5,null],"optional":2,"required":1}"#,
    ])
    func roundTripsVariablesAndInputs(_ json: String) throws {
        let data = Data(json.utf8)
        let variables = try JSONDecoder().decode(DefaultsQuery.Variables.self, from: data)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        #expect(try encoder.encode(variables) == data)
    }

    @Test
    func rejectsNullForNonNullVariableWithDefault() {
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(DefaultsQuery.Variables.self, from: Data(#"{"required":null}"#.utf8))
        }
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
            list: .value([.value(5), .null]),
        ).variables
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys

        let data = try encoder.encode(variables)
        let json = try #require(String(data: data, encoding: .utf8))

        let decoded = try JSONDecoder().decode(DefaultsQuery.Variables.self, from: data)
        #expect(decoded.list == variables.list)
        #expect(json == #"{"input":{},"list":[5,null],"optional":null,"required":3}"#)
    }
}
