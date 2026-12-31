import struct Foundation.Data
import class Foundation.JSONDecoder
import enum Swift.DecodingError
import typealias Swift.Void
import Testing
// periphery:ignore - Periphery cannot see the plugin-generated types used below.
@testable import PluginFixtures

struct GraphQLCodegenPluginTests {
    @Test
    func decodesMetatypeNamesAsNestedTypesAndKeys() throws {
        let json = Data("""
        {
          "type": {"name":"Leia"}, "protocol": {"id":"1"},
          "keys": {"Type":"Ada","Protocol":"2","name":"Ada"},
          "value":"DEADBEEF-0000-4000-8000-000000000000"
        }
        """.utf8)
        let result = try JSONDecoder().decode(MetatypeNamesQuery.Data.self, from: json)
        #expect(result.type.name == "Leia")
        #expect(result.protocol.id == "1")
        #expect(result.keys.Type == "Ada")
        #expect(result.keys.Protocol == "2")
    }

    @Test
    func decodesEscapedKeysAndNestedStringType() throws {
        let json = Data("""
        {"choice":"_","string":{"name":"Leia"},"_":"Query","init":"Query","value":"00000000-0000-0000-0000-000000000001"}
        """.utf8)
        let result = try JSONDecoder().decode(EscapedNamesQuery.Data.self, from: json)
        #expect(result.choice == .known(.`_`))
        #expect(result.string.name == "Leia")
        #expect(result.`_` == "Query")
        #expect(result.`init` == "Query")
    }

    @Test
    func preservesKeywordArgumentsAndFragmentFields() throws {
        let query = KeywordArgumentsQuery(self: 1, self_: 2, where: Bounds(limits: [3], self: .value(4)))
        #expect(query.variables.`self` == 1)
        #expect(query.variables.self_ == 2)
        #expect(query.variables.where.`self` == .value(4))
        let data = try query.response(from: Data(#"{"count":5,"other":6,"self":"Query"}"#.utf8))
        #expect(data.fragment(.selfName).`self` == "Query")
    }

    @Test
    func preservesVariableNamedAfterVariablesType() {
        let query = ShadowedVariablesQuery(Variables: 7, bounds: Bounds(limits: [1]))
        #expect(query.variables.Variables == 7)
    }

    @Test
    func usesInt32ForConfiguredInputsAndResponses() throws {
        let query = CountQuery(offset: Int32.min, bounds: Bounds(limits: [Int32.max]))
        let decode = GraphQLRequest<CountQuery>.defaultDecoder
        guard case .executionResult(let result) = try decode(query, Data(#"{"data":{"count":2147483647}}"#.utf8)) else {
            Issue.record("Expected an execution result")
            return
        }
        let count: Int32 = try #require(result.data).count
        #expect(count == .max)
        #expect(throws: DecodingError.self) {
            try decode(query, Data(#"{"data":{"count":2147483648}}"#.utf8))
        }
    }

    @Test
    func decodesScalarPropertiesNamedAfterTheirTypes() throws {
        let json = Data("""
        {
          "viewer":{"ID":"1","__Decoded_ID":"Leia","name":"Leia"},
          "UUID":"DEADBEEF-0000-4000-8000-000000000000",
          "value":"DEADBEEF-0000-4000-8000-000000000001"
        }
        """.utf8)
        let data = try JSONDecoder().decode(ShadowedScalarPropertiesQuery.Data.self, from: json)
        #expect(data.viewer.ID == "1")
        #expect(data.UUID.uuidString == "DEADBEEF-0000-4000-8000-000000000000")
    }

    @Test
    func decodesBuiltInScalarsAlongsideSchemaTypesWithTheSameSwiftNames() throws {
        let query = ScalarNamesQuery(enabled: true, input: Scores(values: [1.5]))
        let json = Data("""
        {"data":{"flag":true,"choice":"YES","score":2.5,"amount":"3"},"extensions":{"active":true,"rate":1.5}}
        """.utf8)
        guard case .executionResult(let result) = try GraphQLRequest<ScalarNamesQuery>.defaultDecoder(query, json) else {
            Issue.record("Expected an execution result")
            return
        }
        let data = try #require(result.data)
        #expect(data.flag)
        #expect(data.choice == .known(.YES))
        #expect(data.score == 2.5)
        #expect(data.amount == "3")
    }

    @Test
    func decodesShadowedNestedTypesWhenSelfIsAlsoShadowed() throws {
        let json = Data("""
        {
          "Self": {"Friends":[{"id":"1"}],"Self":"2","name":"Leia"},
          "viewer": {"id":"3"},
          "other": {"id":"4"}
        }
        """.utf8)
        let data = try JSONDecoder().decode(ShadowedSelfQuery.Data.self, from: json)
        #expect(data.Self.Friends.first?.id == "1")
        #expect(data.Self.Self == "2")
    }

    @Test
    func decodesShadowedNestedTypesAndDecodingContext() throws {
        let json = Data("""
        {
          "Profile": {
            "Friends":[{"id":"1"}],"peers":[{"id":"2"}],"Peers":"3","name":"Leia",
            "graphQLResponseDecodingContext":{"id":"6"}
          },
          "viewer": {"id":"4"},
          "other": {"id":"5"}
        }
        """.utf8)
        let decoder = JSONDecoder()
        decoder.userInfo[.graphQLResponseDecodingContext] = ShadowedResponseTypesQuery(show: true).responseDecodingContext
        let viewer = try decoder.decode(ShadowedResponseTypesQuery.Data.self, from: json).Profile
        #expect(viewer.graphQLResponseDecodingContext?.id == "6")
        #expect(viewer.Friends.first?.id == "1")
        #expect(viewer.peers.first?.id == "2")
        #expect(viewer.Peers == "3")
    }
}
