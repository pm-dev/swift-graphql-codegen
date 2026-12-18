import struct Foundation.Data
import class Foundation.JSONDecoder
import class Foundation.JSONEncoder
import struct Swift.Bool
import enum Swift.DecodingError
import struct Swift.String
import typealias Swift.Void
import Testing
// periphery:ignore - Periphery cannot see the plugin-generated types used below.
@testable import PluginFixtures

struct GraphQLCodegenPluginTests {
    @Test
    func decodesSingleFieldWhenSkippedFragmentOmitsTypename() throws {
        let json = Data(#"{"heroes":[{"id":"1"}]}"#.utf8)
        let data = try JSONDecoder().decode(SkippedCrewQuery.Data.self, from: json)
        #expect(data.heroes.first?.id == "1")
    }

    @Test
    func fieldAliasesDoNotRenameResponseCases() throws {
        let json = Data("""
        [{"__typename":"Human","other":{"id":"1"},"human":{"name":"Leia"},"height":1.5},
         {"__typename":"Droid","other":{"id":"2"},"human":{"name":"R2"}}]
        """.utf8)
        let heroes = try JSONDecoder().decode([ShadowedResponseEnumsQuery.Data.Collisions].self, from: json)
        guard case .human(let human) = heroes[0], case .other(let other) = heroes[1] else {
            Issue.record("Expected stable case names")
            return
        }
        #expect(human.height == 1.5)
        #expect(other.__typename == "Droid")
        #expect(heroes.map { $0.other.id } == ["1", "2"])
        #expect(heroes.map { $0.human.name } == ["Leia", "R2"])
    }

    @Test(arguments: [true, false])
    func projectsConditionalNonNullUnion(show: Bool) throws {
        let json = show
            ? Data(#"{"heroes":[{"id":"1","result":{"__typename":"Post","title":"Hello"}}]}"#.utf8)
            : Data(#"{"heroes":[{"id":"1"}]}"#.utf8)
        let decoder = JSONDecoder()
        decoder.userInfo[.graphQLResponseDecodingContext] = ConditionalResultQuery(show: show).responseDecodingContext
        let data = try decoder.decode(ConditionalResultQuery.Data.self, from: json)
        if show {
            guard case .post(let post) = data.heroes[0].__asResultDetails?.result else {
                Issue.record("Expected a post")
                return
            }
            #expect(post.title == "Hello")
        } else {
            #expect(data.heroes[0].__asResultDetails == nil)
        }
    }

    @Test
    func projectsConditionalListOfConcreteSelections() throws {
        let json = Data(#"{"data":{"heroes":[{"id":"1","__typename":"Human","name":"Luke","height":1.7}]}}"#.utf8)
        let operation = ConditionalRosterQuery(show: true)
        guard case .executionResult(let result) = try GraphQLRequest<ConditionalRosterQuery>.defaultDecoder(operation, json)
        else {
            Issue.record("Expected an execution result")
            return
        }
        guard case .human(let human) = result.data?.__asRoster?.heroes.first else {
            Issue.record("Expected a human")
            return
        }
        #expect(human.height == 1.7)
    }

    @Test(arguments: [true, false])
    func decodesDiscriminatorSelectedOnlyInsideConditionalFragment(show: Bool) throws {
        let json = show
            ? Data(#"{"data":{"heroes":[{"id":"1","__typename":"Human","name":"Luke","height":1.7}]}}"#.utf8)
            : Data(#"{"data":{"heroes":[{"id":"1"}]}}"#.utf8)
        guard case .executionResult(let result) = try GraphQLRequest<OptionalCrewQuery>.defaultDecoder(
            OptionalCrewQuery(show: show),
            json
        ) else {
            Issue.record("Expected an execution result")
            return
        }
        let hero = try #require(result.data?.heroes.first)
        #expect(hero.__asCrewMember?.name == (show ? "Luke" : nil))
        #expect(hero.__typename == (show ? "Human" : nil))
    }

    @Test
    func specializesSharedChildrenAndProjectsTheirCommonShape() throws {
        let input = Data("""
        {"heroes":[{"__typename":"Human","companion":{"id":"1","name":"Leia",
                     "contacts":[null,{"id":"3","name":"Han"}],"parent":{"id":"4","name":"Anakin"}}},
                   {"__typename":"Alien","companion":{"id":"2","contacts":[{"id":"5"}]}}]}
        """.utf8)
        var data = try JSONDecoder().decode(HumanCompanionsQuery.Data.self, from: input)
        guard case .human(var human) = data.heroes[0] else {
            Issue.record("Expected a human")
            return
        }
        let contact: String = try #require(human.companion.contacts?[1]).name
        #expect(contact == "Han")
        #expect(data.heroes[0].companion.parent?.id == "4")
        #expect(data.heroes[1].companion.contacts?[0]?.id == "5")
        #expect(human.__asHumanDetails.companion.contacts?.map { $0?.name } == [nil, "Han"])
        let name: String = human.companion.name
        #expect(name == "Leia")
        human.companion.name = "Han"
        data.heroes[0] = .human(human)
        #expect(data.heroes[0].__asHumanDetails?.companion.name == "Han")
        #expect(data.heroes.map { $0.companion.id } == ["1", "2"])
        #expect(try JSONDecoder().decode(HumanCompanionsQuery.Data.self, from: JSONEncoder().encode(data)) == data)
    }

    @Test
    func roundTripsNullAlongsideConditionalSpread() throws {
        let input = Data(#"{"viewer":{"id":"1","name":"Leia","parent":null}}"#.utf8)
        let decoder = JSONDecoder()
        decoder.userInfo[.graphQLResponseDecodingContext] = SpreadPathsQuery(show: false).responseDecodingContext
        let data = try decoder.decode(SpreadPathsQuery.Data.self, from: input)
        let encoded = try JSONEncoder().encode(data)
        #expect(try decoder.decode(SpreadPathsQuery.Data.self, from: encoded) == data)
    }

    @Test(arguments: [true, false])
    func nestedSpreadUsesItsOwnDirective(show: Bool) throws {
        let json = Data(#"{"data":{"viewer":{"id":"1","name":"Leia"}}}"#.utf8)
        let decode = GraphQLRequest<SpreadPathsQuery>.defaultDecoder
        guard case .executionResult(let response) = try decode(SpreadPathsQuery(show: show), json) else {
            Issue.record("Expected an execution result")
            return
        }
        let viewer = try #require(response.data?.viewer)
        #expect(viewer.__asCompanionDetails.name == "Leia")
        #expect(viewer.__asSummary.__asCompanionDetails?.name == (show ? "Leia" : nil))
    }

    @Test
    func concreteSelectionsShareMutableFieldsAndRoundTrip() throws {
        let json = Data("""
        {"heroes":[
          {"__typename":"Human","id":"1","name":"Leia","height":1.5},
          {"__typename":"Droid","id":"2","name":"R2","primaryFunction":"Astromech","serialNumber":"42"},
          {"__typename":"Alien","id":"3","name":"E.T."}
        ]}
        """.utf8)
        var data = try JSONDecoder().decode(HeroesQuery.Data.self, from: json)
        for i in data.heroes.indices {
            switch data.heroes[i] {
            case .human(var human):
                human.name += "!"
                data.heroes[i] = .human(human)
            case .droid(var droid):
                droid.name += "!"
                data.heroes[i] = .droid(droid)
            case .other(var other):
                other.name += "!"
                data.heroes[i] = .other(other)
            }
            #expect(data.heroes[i].__asCharacterDetails.name == data.heroes[i].name)
        }
        guard case .human(let human) = data.heroes[0],
              case .droid(let droid) = data.heroes[1],
              case .other(let other) = data.heroes[2] else {
            Issue.record("Unexpected hero cases")
            return
        }
        let height: Swift::Double = human.height
        let fragment: Droid = droid.__asDroid
        #expect(height == 1.5)
        #expect(droid.serialNumber == "42")
        #expect(fragment.name == "R2!")
        #expect(data.heroes.map { $0.__asDroid } == [nil, fragment, nil])
        #expect(other.__typename == "Alien")
        let encoded = try JSONEncoder().encode(data)
        #expect(try JSONDecoder().decode(HeroesQuery.Data.self, from: encoded) == data)
    }

    @Test
    func encodesMergedFieldsAndMembershipAfterMutation() throws {
        let input = Data(#"{"results":[{"__typename":"Employee","__matchesNamed":"Employee","name":"Ada"}]}"#.utf8)
        var response = try JSONDecoder().decode(SearchQuery.Data.self, from: input)
        let snapshot = response.results[0].__asLabel
        response.results[0].name = "Grace"
        #expect(snapshot?.name == "Ada")
        #expect(response.results[0].__asLabel?.name == "Grace")
        let encoded = try JSONEncoder().encode(response)
        let fields = try JSONDecoder().decode([String: [[String: String]]].self, from: encoded)
        #expect(fields["results"] == [["__typename": "Employee", "__matchesNamed": "Employee", "name": "Grace"]])
        #expect(try JSONDecoder().decode(SearchQuery.Data.self, from: encoded) == response)
    }

    @Test
    func projectsMergedOptionalObjectsAndLists() throws {
        let json = Data(#"{"viewer":{"parent":{"id":"1","name":"Leia"},"contacts":[null,{"id":"2","name":"Han"}]}}"#.utf8)
        let viewer = try JSONDecoder().decode(DirectoryQuery.Data.self, from: json).viewer
        #expect(viewer.__asNames.parent?.name == "Leia")
        #expect(viewer.__asIdentifiers.parent?.id == "1")
        #expect(viewer.__asNames.contacts?.map { $0?.name } == [nil, "Han"])
        #expect(viewer.__asIdentifiers.contacts?.map { $0?.id } == [nil, "2"])
    }

    @Test
    func decodesAbstractFragmentsUsingServerMembership() throws {
        let json = Data("""
        {"results":[
          {"__typename":"Viewer","__matchesNamed":"Viewer","__matchesOtherResult":"Viewer","name":"Leia"},
          {"__typename":"Post"},
          {"__typename":"Employee","__matchesNamed":"Employee","name":"Ada"},
          {"__typename":"Contractor","name":"Grace","__matchesOtherResult":"Contractor"}
        ]}
        """.utf8)
        let results = try JSONDecoder().decode(SearchQuery.Data.self, from: json).results
        #expect(results.map { $0.__asLabel?.name } == ["Leia", nil, "Ada", nil])
        #expect(results.map { $0.__asOther?.__typename } == ["Viewer", nil, nil, "Contractor"])
        let missingName = Data(#"{"results":[{"__typename":"Employee","__matchesNamed":"Employee"}]}"#.utf8)
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(SearchQuery.Data.self, from: missingName)
        }
    }

    @Test
    func decodesMarkerInsideFragmentWithoutOtherFields() throws {
        let json = Data(#"{"results":[{"__matchesNamed_ResultFields":"Employee","name":"Ada"},{}]}"#.utf8)
        let results = try JSONDecoder().decode(IndirectQuery.Data.self, from: json).results
        #expect(results.map { $0.__asResultFields.__asLabel?.name } == ["Ada", nil])
    }

    @Test
    func mergedChildUsesTheMarkerForItsAbstractAncestor() throws {
        let json = Data("""
        {"heroes":[
          {"companion":{"id":"1","__matchesNamed":"Viewer","name":"Ada"}},
          {"companion":{"id":"2"}}
        ]}
        """.utf8)
        let heroes = try JSONDecoder().decode(NestedSearchQuery.Data.self, from: json).heroes
        #expect(heroes.map { $0.companion.__asLabel?.name } == ["Ada", nil])
    }

    @Test
    func concreteSpreadMergedWithMarkerStillRequiresHumanParent() throws {
        let json = Data("""
        {"heroes":[
          {"__typename":"Human","result":{"__typename":"Viewer","__matchesNamed":"Viewer","name":"Ada"}},
          {"__typename":"Droid","result":{"__typename":"Viewer"}}
        ]}
        """.utf8)
        let heroes = try JSONDecoder().decode(HeroResultsQuery.Data.self, from: json).heroes
        guard case .human(let human) = heroes[0] else {
            Issue.record("Expected a human")
            return
        }
        #expect(human.result.__asLabel?.name == "Ada")
        #expect(heroes.map { $0.result.__typename } == ["Viewer", "Viewer"])
    }

    @Test
    func repeatedAbstractSpreadsRespectTheirOwnDirectives() throws {
        let decode = GraphQLRequest<ConditionalSearchQuery>.defaultDecoder
        let json = Data(#"{"data":{"results":[{"__matchesNamed":"Employee","name":"Ada"}]}}"#.utf8)
        for show in [true, false] {
            guard case .executionResult(let result) = try decode(ConditionalSearchQuery(show: show), json) else {
                Issue.record("Expected an execution result")
                return
            }
            let data = try #require(result.data)
            #expect(data.results.first?.__asLabel?.name == (show ? "Ada" : nil))
        }
    }

    @Test(arguments: [true, false], [true, false])
    func siblingFragmentsShareMembershipButRespectTheirOwnDirectives(showLabel: Bool, hideKind: Bool) throws {
        #expect(!SharedMarkerQuery.document.contains("__matchesNamed_2"))
        let query = SharedMarkerQuery(showLabel: showLabel, hideKind: hideKind)
        let json = Data(#"{"data":{"results":[{"__matchesNamed":"Employee","name":"Ada","__typename":"Employee"}]}}"#.utf8)
        guard case .executionResult(let result) = try GraphQLRequest<SharedMarkerQuery>.defaultDecoder(query, json) else {
            Issue.record("Expected an execution result")
            return
        }
        let item = try #require(result.data?.results.first)
        #expect(item.__asLabel?.name == (showLabel ? "Ada" : nil))
        #expect(item.__asKind?.__typename == (hideKind ? nil : "Employee"))
    }

    @Test
    func decodesFragmentsWhoseConstructorsAreShadowedByProperties() throws {
        let json = Data("""
        {
          "viewer": {"CompanionDetails":"1","name":"Leia"},
          "results": [{"Label":"Viewer","__matchesNamed":"Viewer","name":"Ada"},{"Label":"Post"}]
        }
        """.utf8)
        let data = try JSONDecoder().decode(ShadowedFragmentConstructorsQuery.Data.self, from: json)
        #expect(data.viewer.CompanionDetails == "1")
        #expect(data.viewer.__asCompanionDetails.name == "Leia")
        #expect(data.results.map { $0.__asLabel?.name } == ["Ada", nil])
    }

    @Test
    func decodesShadowedFragmentAsItsTopLevelType() throws {
        let json = Data(#"{"viewer":{"avatar":[{"id":"1"}],"__AvatarFragment":"2","name":"Leia"}}"#.utf8)
        let viewer = try JSONDecoder().decode(ShadowedFragmentQuery.Data.self, from: json).viewer
        let fragment: Avatar = viewer.__asAvatar
        #expect(viewer.avatar.first?.id == "1")
        #expect(fragment.name == "Leia")
    }

    @Test
    func decodesFragmentsNamedAfterSwiftScalars() throws {
        let json = Data(#"{"viewer":{"name":"Leia"},"count":7}"#.utf8)
        let result = try JSONDecoder().decode(ShadowedScalarsQuery.Data.self, from: json)
        #expect(result.__asSwift.__asString.viewer.name == "Leia")
        #expect(result.__asInt.count == 7)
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
        #expect(hidden.data?.viewer.__asCompanionDetails == nil)
        #expect(visible.data?.viewer.__asCompanionDetails?.name == "Leia")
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
        #expect(hidden.data?.__asBasicViewer.viewer.id == "1")
        #expect(hidden.data?.viewer.__asCompanionDetails == nil)
        #expect(hidden.data?.other.__asCompanionDetails == nil)
        #expect(visible.data?.viewer.__asCompanionDetails?.name == "Leia")
        #expect(visible.data?.other.__asCompanionDetails?.name == "Leia")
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
          "Profile": {"Friends":[{"id":"1"}],"peers":[{"id":"2"}],"Peers":"3","name":"Leia"},
          "viewer": {"id":"4"},
          "other": {"id":"5"}
        }
        """.utf8)
        let viewer = try JSONDecoder().decode(ShadowedResponseTypesQuery.Data.self, from: json).Profile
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
        guard case .human(let human) = result.heroes[0] else {
            Issue.record("Expected a human")
            return
        }
        #expect(human.companion.__asCompanionDetails.name == "Leia")
        #expect(result.heroes.map { $0.companion.id } == ["1", "2"])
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
