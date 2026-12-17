import struct Foundation.Data
import class Foundation.JSONDecoder
import enum Swift.DecodingError
import struct Swift.String
import typealias Swift.Void
import Testing
@testable import PluginFixtures

struct GraphQLCodegenPluginTests {
    @Test
    func decodesFragmentsNamedAfterSwiftScalars() throws {
        let json = Data(#"{"viewer":{"name":"Leia"},"count":7}"#.utf8)
        let result = try JSONDecoder().decode(ShadowedScalarsQuery.Data.self, from: json)
        #expect(result.__Swift.__String.viewer.name == "Leia")
        #expect(result.__Int.count == 7)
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
    func buildToolPluginGeneratesCompilableSources() {
        #expect(String(describing: PluginFixture().operationType) == "ValueQuery")
    }

    @Test
    func decodesFragmentsUsingEffectiveOperationVariables() throws {
        let decode = GraphQLRequest<DetailsQuery>.defaultDecoder
        let basic = Data(#"{"data":{"viewer":{"id":"1"}}}"#.utf8)
        let full = Data(#"{"data":{"viewer":{"id":"1","name":"Leia"}}}"#.utf8)
        guard case .executionResult(let hidden) = try decode(DetailsQuery(show: .value(false)), basic),
              case .executionResult(let visible) = try decode(DetailsQuery(), full) else {
            Issue.record("Expected execution results")
            return
        }
        let id: String = try #require(hidden.data).viewer.id
        #expect(id == "1")
        #expect(hidden.data?.viewer.__CompanionDetails == nil)
        #expect(visible.data?.viewer.__CompanionDetails?.name == "Leia")
    }

    @Test
    func respectsParentDirectiveWhenAnotherFragmentSelectsTheSameObject() throws {
        let decode = GraphQLRequest<ViewerWithDetailsQuery>.defaultDecoder
        let basic = Data(#"{"data":{"viewer":{"id":"1"},"other":{"id":"1"}}}"#.utf8)
        let full = Data(#"{"data":{"viewer":{"id":"1","name":"Leia"},"other":{"id":"1","name":"Leia"}}}"#.utf8)
        guard case .executionResult(let hidden) = try decode(ViewerWithDetailsQuery(details: false), basic),
              case .executionResult(let visible) = try decode(ViewerWithDetailsQuery(details: true), full) else {
            Issue.record("Expected execution results")
            return
        }
        #expect(hidden.data?.__BasicViewer.viewer.id == "1")
        #expect(hidden.data?.viewer?.__CompanionDetails == nil)
        #expect(hidden.data?.other?.__CompanionDetails == nil)
        #expect(visible.data?.viewer?.__CompanionDetails?.name == "Leia")
        #expect(visible.data?.other?.__CompanionDetails?.name == "Leia")
    }

    @Test
    func decodesConditionalSubfieldsOfARequiredObject() throws {
        let decoder = JSONDecoder()
        let basic = try decoder.decode(MergedViewerQuery.Data.self, from: Data(#"{"viewer":{"id":"1"}}"#.utf8))
        #expect(basic.viewer.id == "1")
        #expect(basic.viewer.name == nil)

        let full = try decoder.decode(MergedViewerQuery.Data.self, from: Data(#"{"viewer":{"id":"1","name":"Leia"}}"#.utf8))
        #expect(full.viewer.name == "Leia")
    }

    @Test
    func keepsSharedListFieldsRequiredWhenTheFirstBranchIsSkipped() throws {
        let decoder = JSONDecoder()
        let response = Data(#"{"viewer":{"friends":[{"id":"1"}]}}"#.utf8)
        let result = try decoder.decode(FriendsQuery.Data.self, from: response)
        #expect(result.viewer.friends[0].id == "1")
        #expect(result.viewer.friends[0].name == nil)

        let missingID = Data(#"{"viewer":{"friends":[{}]}}"#.utf8)
        #expect(throws: DecodingError.self) {
            try decoder.decode(FriendsQuery.Data.self, from: missingID)
        }
    }

    @Test
    func decodesCompanionFragmentOnlyForHumanParents() throws {
        let data = Data(
            """
            {"heroes":[
              {"__typename":"Human","companion":{"id":"1","name":"Leia"}},
              {"__typename":"Droid","companion":{"id":"2"}}
            ]}
            """.utf8
        )

        let result = try JSONDecoder().decode(CompanionsQuery.Data.self, from: data)
        #expect(result.heroes[0].companion.__CompanionDetails?.name == "Leia")
        #expect(result.heroes[1].companion.__CompanionDetails == nil)
    }

    @Test
    func decodesDeprecatedFieldAlongsideFragment() throws {
        let json = #"{"container":"legacy","value":"DEADBEEF-0000-4000-8000-000000000000"}"#
        let response = try JSONDecoder().decode(ValueQuery.Data.self, from: Data(json.utf8))
        @diagnose(DeprecatedDeclaration, as: ignored)
        let oldValue = response.container

        #expect(oldValue == "legacy")
    }
}
