import struct Foundation.Data
import class Foundation.JSONDecoder
import struct Swift.Bool
import enum Swift.DecodingError
import struct Swift.String
import typealias Swift.Void
import Testing
// periphery:ignore - Periphery cannot see the plugin-generated types used below.
@testable import PluginFixtures

struct GraphQLCodegenPluginTests {
    @Test
    func decodesAbstractFragmentsUsingServerMembership() throws {
        let json = Data("""
        {"results":[
          {"__typename":"Viewer","__gql_0":"Viewer","__gql_1":"Viewer","name":"Leia"},
          {"__typename":"Post"},
          {"__typename":"Employee","__gql_0":"Employee","name":"Ada"},
          {"__typename":"Contractor","name":"Grace","__gql_1":"Contractor"}
        ]}
        """.utf8)
        let results = try JSONDecoder().decode(SearchQuery.Data.self, from: json).results
        #expect(results.map { $0.__Label?.name } == ["Leia", nil, "Ada", nil])
        #expect(results.map { $0.__Other?.__typename } == ["Viewer", nil, nil, "Contractor"])
        let missingName = Data(#"{"results":[{"__typename":"Employee","__gql_0":"Employee"}]}"#.utf8)
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(SearchQuery.Data.self, from: missingName)
        }
    }

    @Test
    func decodesMarkerInsideFragmentWithoutOtherFields() throws {
        let json = Data(#"{"results":[{"__gql_0_ResultFields":"Employee","name":"Ada"},{}]}"#.utf8)
        let results = try JSONDecoder().decode(IndirectQuery.Data.self, from: json).results
        #expect(results.map { $0.__ResultFields.__Label?.name } == ["Ada", nil])
    }

    @Test
    func mergedChildUsesTheMarkerForItsAbstractAncestor() throws {
        let json = Data("""
        {"heroes":[
          {"companion":{"id":"1","__gql_0":"Viewer","name":"Ada"}},
          {"companion":{"id":"2"}}
        ]}
        """.utf8)
        let heroes = try JSONDecoder().decode(NestedSearchQuery.Data.self, from: json).heroes
        #expect(heroes.map { $0.companion.__Label?.name } == ["Ada", nil])
    }

    @Test
    func concreteSpreadMergedWithMarkerStillRequiresHumanParent() throws {
        let json = Data("""
        {"heroes":[
          {"__typename":"Human","result":{"__typename":"Viewer","__gql_0":"Viewer","name":"Ada"}},
          {"__typename":"Droid","result":{"__typename":"Viewer"}}
        ]}
        """.utf8)
        let heroes = try JSONDecoder().decode(HeroResultsQuery.Data.self, from: json).heroes
        #expect(heroes.map { $0.result.__Label?.name } == ["Ada", nil])
    }

    @Test
    func repeatedAbstractSpreadsRespectTheirOwnDirectives() throws {
        let decode = GraphQLRequest<ConditionalSearchQuery>.defaultDecoder
        let json = Data(#"{"data":{"results":[{"__gql_0":"Employee","name":"Ada"}]}}"#.utf8)
        for show in [true, false] {
            guard case .executionResult(let result) = try decode(ConditionalSearchQuery(show: show), json) else {
                Issue.record("Expected an execution result")
                return
            }
            let data = try #require(result.data)
            #expect(data.results.first?.__Label?.name == (show ? "Ada" : nil))
        }
    }

    @Test(arguments: [true, false], [true, false])
    func siblingFragmentsShareMembershipButRespectTheirOwnDirectives(showLabel: Bool, hideKind: Bool) throws {
        #expect(!SharedMarkerQuery.document.contains("__gql_1"))
        let query = SharedMarkerQuery(showLabel: showLabel, hideKind: hideKind)
        let json = Data(#"{"data":{"results":[{"__gql_0":"Employee","name":"Ada","__typename":"Employee"}]}}"#.utf8)
        guard case .executionResult(let result) = try GraphQLRequest<SharedMarkerQuery>.defaultDecoder(query, json) else {
            Issue.record("Expected an execution result")
            return
        }
        let item = try #require(result.data?.results.first)
        #expect(item.__Label?.name == (showLabel ? "Ada" : nil))
        #expect(item.__Kind?.__typename == (hideKind ? nil : "Employee"))
    }

    @Test
    func decodesFragmentsWhoseConstructorsAreShadowedByProperties() throws {
        let json = Data("""
        {
          "viewer": {"CompanionDetails":"1","name":"Leia"},
          "results": [{"Label":"Viewer","__gql_0":"Viewer","name":"Ada"},{"Label":"Post"}]
        }
        """.utf8)
        let data = try JSONDecoder().decode(ShadowedFragmentConstructorsQuery.Data.self, from: json)
        #expect(data.viewer.CompanionDetails == "1")
        #expect(data.viewer.__CompanionDetails.name == "Leia")
        #expect(data.results.map { $0.__Label?.name } == ["Ada", nil])
    }

    @Test
    func decodesShadowedFragmentAsItsTopLevelType() throws {
        let json = Data(#"{"viewer":{"avatar":[{"id":"1"}],"__AvatarFragment":"2","name":"Leia"}}"#.utf8)
        let viewer = try JSONDecoder().decode(ShadowedFragmentQuery.Data.self, from: json).viewer
        let fragment: Avatar = viewer.__Avatar
        #expect(viewer.avatar.first?.id == "1")
        #expect(fragment.name == "Leia")
    }

    @Test
    func decodesFragmentsNamedAfterSwiftScalars() throws {
        let json = Data(#"{"viewer":{"name":"Leia"},"count":7}"#.utf8)
        let result = try JSONDecoder().decode(ShadowedScalarsQuery.Data.self, from: json)
        #expect(result.__Swift.__String.viewer.name == "Leia")
        #expect(result.__Int.count == 7)
    }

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
    func decodesNestedTypesShadowedByTheirOwnOrSiblingProperties() throws {
        let json = Data("""
        {
          "Viewer": {"Friends":[{"id":"1"}],"peers":[{"id":"2"}],"Peers":"3","name":"Leia"},
          "viewer": {"id":"4"},
          "other": {"id":"5"}
        }
        """.utf8)
        let viewer = try JSONDecoder().decode(ShadowedResponseTypesQuery.Data.self, from: json).Viewer
        #expect(viewer.Friends.first?.id == "1")
        #expect(viewer.peers.first?.id == "2")
        #expect(viewer.Peers == "3")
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
