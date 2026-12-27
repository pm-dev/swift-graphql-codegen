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

struct ResponseSelectionTests {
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
            : Data(#"{"data":{"heroes":[{"id":"1","__typename":42,"name":false}]}}"#.utf8)
        guard case .executionResult(let result) = try GraphQLRequest<OptionalCrewQuery>.defaultDecoder(
            OptionalCrewQuery(show: show),
            json,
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

    @Test(arguments: [true, false])
    func roundTripsOptionalParentAlongsideConditionalSpread(hasParent: Bool) throws {
        let input = hasParent
            ? Data(#"{"viewer":{"id":"1","name":"Leia","parent":{"id":"2"}}}"#.utf8)
            : Data(#"{"viewer":{"id":"1","name":"Leia","parent":null}}"#.utf8)
        let decoder = JSONDecoder()
        decoder.userInfo[.graphQLResponseDecodingContext] = SpreadPathsQuery(show: false).responseDecodingContext
        let data = try decoder.decode(SpreadPathsQuery.Data.self, from: input)
        #expect(data.viewer.parent?.id == (hasParent ? "2" : nil))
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

    @Test(arguments: [true, false])
    func projectsSharedFieldsOnlyWhenTypeAndDirectiveMatch(show: Bool) throws {
        let query = SharedHeroFieldsQuery(show: show)
        #expect(SharedHeroFieldsQuery.document.contains("__matchesPilot_PilotName"))
        let decoder = JSONDecoder()
        decoder.userInfo[.graphQLResponseDecodingContext] = query.responseDecodingContext
        let json = Data("""
        {"heroes":[
          {"__typename":"Human","__matchesPilot_PilotName":"Human","name":"Luke","height":1.7},
          {"__typename":"Droid","name":"R2","serialNumber":"42"},
          {"__typename":"Alien","__matchesPilot_PilotName":"Alien","name":"Chewie"},
          {"__typename":"Wookiee","name":"Han"}
        ]}
        """.utf8)
        let data = try decoder.decode(SharedHeroFieldsQuery.Data.self, from: json)
        let names = data.heroes.map { $0.__asPilotName.name }
        #expect(names == (show ? ["Luke", nil, "Chewie", nil] : [nil, nil, nil, nil]))
        guard case .human(let human) = data.heroes[0].__asHumanHeight else {
            Issue.record("Expected a human")
            return
        }
        #expect(human.height == (show ? 1.7 : nil))
        let encoded = try JSONEncoder().encode(data)
        #expect(try decoder.decode(SharedHeroFieldsQuery.Data.self, from: encoded) == data)
    }

    @Test
    func specializesOverlappingFragmentsAndProjectsNestedCases() throws {
        let json = Data("""
        {"heroes":[
          {"__typename":"Human","__matchesPilot":"Human","id":"1","name":"Luke","height":1.7,"callSign":"Red Five",
           "companion":{"id":"4","name":"Leia","pilotName":"Leia"}},
          {"__typename":"Droid","id":"2","name":"R2","serialNumber":"42","companion":{"id":"5"}},
          {"__typename":"Alien","__matchesPilot":"Alien","id":"3","name":"Chewie","callSign":"Falcon",
           "companion":{"id":"6","name":"Han","pilotName":"Han"}},
          {"__typename":"Wookiee","id":"7","name":"Tarfful","companion":{"id":"8"}}
        ]}
        """.utf8)
        var data = try JSONDecoder().decode(CrewQuery.Data.self, from: json)
        guard case .human(var updated) = data.heroes[0] else {
            Issue.record("Expected a human")
            return
        }
        updated.name = "Skywalker"
        data.heroes[0] = .human(updated)
        guard case .human(let human) = data.heroes[0],
              case .human(let member) = data.__asRoster.heroes[0],
              case .other(let droid) = data.__asRoster.heroes[1] else {
            Issue.record("Expected the fragment to distinguish only Human")
            return
        }
        let pilot: PilotDetails = human.__asPilotDetails
        let companion: String = human.companion.name
        #expect(companion == "Leia")
        #expect(data.heroes.map { $0.companion.id } == ["4", "5", "6", "8"])
        #expect(human.companion.pilotName == "Leia")
        #expect(human.companion.__asCompanionDetails.name == "Leia")
        guard case .other(let alien) = data.heroes[2], case .other(let wookiee) = data.heroes[3] else {
            Issue.record("Expected both unknown types to use the fallback case")
            return
        }
        #expect(alien.__asPilotDetails?.companion.name == "Han")
        #expect(wookiee.__asPilotDetails == nil)
        #expect(alien.companion.__asCompanionDetails?.name == "Han")
        #expect(wookiee.companion.__asCompanionDetails == nil)
        #expect(pilot.name == "Skywalker")
        #expect(pilot.name == member.name)
        #expect(pilot.name == human.__asCharacterDetails.name)
        #expect(droid.__typename == "Droid")
        #expect(data.heroes.map { $0.__asPilotDetails?.callSign } == ["Red Five", nil, "Falcon", nil])
        #expect(data.__asRoster.heroes.map { $0.name } == ["Skywalker", "R2", "Chewie", "Tarfful"])
        #expect(try JSONDecoder().decode(CrewQuery.Data.self, from: JSONEncoder().encode(data)) == data)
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
    func projectsOnlyTheFriendsSelectedByTheFragment() throws {
        let decoder = JSONDecoder()
        let ids = Data(#"{"viewer":{"friends":[{"id":"1"},{"id":"2"}]}}"#.utf8)
        decoder.userInfo[.graphQLResponseDecodingContext] = FriendListQuery(show: false).responseDecodingContext
        let hidden = try decoder.decode(FriendListQuery.Data.self, from: ids)
        #expect(hidden.viewer.__asFriendNames == nil)

        let skipped = FriendListQuery(show: true, list: .value(false))
        decoder.userInfo[.graphQLResponseDecodingContext] = skipped.responseDecodingContext
        var partial = try decoder.decode(FriendListQuery.Data.self, from: ids)
        let fragment = try #require(partial.viewer.__asFriendNames)
        #expect(fragment.friends == nil)
        #expect(partial.viewer.friends.map(\.id) == ["1", "2"])

        let empty = Data(#"{"viewer":{"friends":[]}}"#.utf8)
        let excluded = try decoder.decode(FriendListQuery.Data.self, from: empty)
        #expect(try #require(excluded.viewer.__asFriendNames).friends == nil)

        let names = Data(#"{"viewer":{"friends":[{"id":"1","displayName":"Leia"}]}}"#.utf8)
        partial.viewer.friends[0].displayName = "Leia"
        partial.viewer.friends[1].displayName = "Han"
        #expect(try #require(partial.viewer.__asFriendNames).friends == nil)

        decoder.userInfo[.graphQLResponseDecodingContext] = FriendListQuery(show: true).responseDecodingContext
        let included = try decoder.decode(FriendListQuery.Data.self, from: empty)
        #expect(included.viewer.__asFriendNames?.friends?.isEmpty == true)
        var full = try decoder.decode(FriendListQuery.Data.self, from: names)
        #expect(full.viewer.__asFriendNames?.friends?.first?.displayName == "Leia")
        full.viewer.friends[0].displayName = nil
        #expect(full.viewer.__asFriendNames == nil)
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
    func concreteChildUsesItsParentMarkerWhenTheFallbackHasTheSameField() throws {
        let json = Data("""
        {"heroes":[
          {"__matchesPilot":"Human","friend":{"__typename":"Human","name":"Leia"}},
          {"friend":{"__typename":"Human"}},
          {"__matchesPilot":"Human","friend":{"__typename":"Droid"}}
        ]}
        """.utf8)
        let decoder = JSONDecoder()
        decoder.userInfo[.graphQLResponseDecodingContext] = PilotFriendsQuery(show: false).responseDecodingContext
        let data = try decoder.decode(PilotFriendsQuery.Data.self, from: json)
        #expect(data.heroes.map { $0.friend.name } == ["Leia", nil, nil])
    }

    @Test
    func mergedChildUsesTheMarkerForItsAbstractAncestor() throws {
        let json = Data("""
        {"heroes":[
          {"__matchesWithCompanion":"Human","companion":{"id":"1","name":"Ada"}},
          {"companion":{"id":"2"}}
        ]}
        """.utf8)
        let data = try JSONDecoder().decode(NestedSearchQuery.Data.self, from: json)
        #expect(data.heroes.map { $0.companion.__asLabel?.name } == ["Ada", nil])
        let encoded = try JSONEncoder().encode(data)
        #expect(try JSONDecoder().decode(NestedSearchQuery.Data.self, from: encoded) == data)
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
        #expect(!ConditionalSearchQuery.document.contains("__matchesOtherResult"))
        #expect(ConditionalSearchQuery.document.contains("__matchesNamed_2"))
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

    @Test(arguments: ["showLabel", "hideKind"])
    func rejectsMissingDirectiveVariables(missing: String) throws {
        let decoder = JSONDecoder()
        var variables = ["showLabel": false, "hideKind": false]
        variables[missing] = nil
        decoder.userInfo[.graphQLResponseDecodingContext] = GraphQLResponseDecodingContext(directiveVariables: variables)
        let json = Data(#"{"results":[{"__matchesNamed":"Employee","name":"Ada","__typename":"Employee"}]}"#.utf8)
        do {
            _ = try decoder.decode(SharedMarkerQuery.Data.self, from: json)
            Issue.record("Expected an error for missing $\(missing)")
        } catch DecodingError.dataCorrupted(let context) {
            #expect(context.debugDescription.contains("$\(missing)"))
            #expect(context.codingPath.first?.stringValue == "results")
            #expect(context.codingPath.last?.intValue == 0)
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
    func ignoresUnselectedValuesAndDecodesSelectedNullableFields() throws {
        let decoder = JSONDecoder()
        let full = Data(#"{"viewer":{"id":"1","name":"Leia","parent":{"id":"2"}}}"#.utf8)
        let invalidName = Data(#"{"viewer":{"id":"1","name":42,"parent":null}}"#.utf8)
        let invalidParent = Data(#"{"viewer":{"id":"1","name":"Leia","parent":false}}"#.utf8)
        #expect(throws: DecodingError.self) {
            try decoder.decode(ViewerDetailsQuery.Data.self, from: full)
        }
        decoder.userInfo[.graphQLResponseDecodingContext] = ViewerDetailsQuery(show: false).responseDecodingContext
        for json in [full, invalidName, invalidParent] {
            let viewer = try decoder.decode(ViewerDetailsQuery.Data.self, from: json).viewer
            #expect(viewer.name == nil)
            #expect(viewer.parent == nil)
        }

        decoder.userInfo[.graphQLResponseDecodingContext] = ViewerDetailsQuery(show: true).responseDecodingContext
        let viewer = try decoder.decode(ViewerDetailsQuery.Data.self, from: full).viewer
        #expect(viewer.name == "Leia")
        #expect(viewer.parent?.id == "2")
        for json in [#"{"viewer":{"id":"1","name":"Leia"}}"#, #"{"viewer":{"id":"1","name":"Leia","parent":null}}"#] {
            let result = try decoder.decode(ViewerDetailsQuery.Data.self, from: Data(json.utf8))
            #expect(result.viewer.parent == nil)
        }
        for (json, key) in [(invalidName, "name"), (invalidParent, "parent")] {
            do {
                _ = try decoder.decode(ViewerDetailsQuery.Data.self, from: json)
                Issue.record("Expected a type mismatch for \(key)")
            } catch DecodingError.typeMismatch(_, let context) {
                #expect(context.codingPath.last?.stringValue == key)
            }
        }
    }

    @Test(arguments: [true, false], [true, false])
    func requiresNameWhenEitherSelectionIncludesIt(show: Bool, hide: Bool) throws {
        let query = SharedNameQuery(show: show, hide: hide)
        let decode = GraphQLRequest<SharedNameQuery>.defaultDecoder
        let selected = show || !hide
        for isNull in [false, true] {
            let friend = isNull ? #"{"id":"2","displayName":null}"# : #"{"id":"2"}"#
            let response = Data("""
            {"data":{"viewer":{"friends":[{"id":"1","displayName":"Leia"},\(friend)]}}}
            """.utf8)
            do {
                _ = try decode(query, response)
                #expect(!selected)
            } catch DecodingError.keyNotFound(let key, let context) {
                #expect(selected && !isNull)
                #expect(key.stringValue == "displayName")
                #expect(context.codingPath.dropLast().map(\.stringValue) == ["data", "viewer", "friends"])
                #expect(context.codingPath.last?.intValue == 1)
            } catch DecodingError.valueNotFound(_, let context) {
                #expect(selected && isNull)
                #expect(context.codingPath.dropLast(2).map(\.stringValue) == ["data", "viewer", "friends"])
                #expect(context.codingPath.dropLast().last?.intValue == 1)
                #expect(context.codingPath.last?.stringValue == "displayName")
            }
        }
    }

    @Test
    func requiresNestedFieldsOnlyForMatchingInlineFragments() throws {
        let decoder = JSONDecoder()
        let other = Data(#"{"heroes":[{"companion":{"id":"1"}}]}"#.utf8)
        _ = try decoder.decode(PilotNamesQuery.Data.self, from: other)
        let pilot = Data(#"{"heroes":[{"__matchesPilot":"Alien","companion":{"id":"1"}}]}"#.utf8)
        do {
            _ = try decoder.decode(PilotNamesQuery.Data.self, from: pilot)
            Issue.record("Expected a missing companion name")
        } catch DecodingError.keyNotFound(let key, let context) {
            #expect(key.stringValue == "name")
            #expect(context.codingPath.last?.stringValue == "companion")
        }
    }

    @Test
    func decodesConditionalSubfieldsOfARequiredObject() throws {
        let decoder = JSONDecoder()
        decoder.userInfo[.graphQLResponseDecodingContext] = MergedViewerQuery(details: false).responseDecodingContext
        let basic = try decoder.decode(MergedViewerQuery.Data.self, from: Data(#"{"viewer":{"id":"1"}}"#.utf8))
        #expect(basic.viewer.id == "1")
        #expect(basic.viewer.name == nil)

        decoder.userInfo[.graphQLResponseDecodingContext] = MergedViewerQuery(details: true).responseDecodingContext
        #expect(throws: DecodingError.self) {
            try decoder.decode(MergedViewerQuery.Data.self, from: Data(#"{"viewer":{"id":"1"}}"#.utf8))
        }
        let full = try decoder.decode(MergedViewerQuery.Data.self, from: Data(#"{"viewer":{"id":"1","name":"Leia"}}"#.utf8))
        #expect(full.viewer.name == "Leia")
    }

    @Test
    func keepsSharedListFieldsRequiredWhenTheFirstBranchIsSkipped() throws {
        let decoder = JSONDecoder()
        let response = Data(#"{"viewer":{"friends":[{"id":"1"}]}}"#.utf8)
        decoder.userInfo[.graphQLResponseDecodingContext] = FriendsQuery(hide: true).responseDecodingContext
        let result = try decoder.decode(FriendsQuery.Data.self, from: response)
        #expect(result.viewer.friends[0].id == "1")
        #expect(result.viewer.friends[0].name == nil)

        let missingID = Data(#"{"viewer":{"friends":[{}]}}"#.utf8)
        do {
            _ = try decoder.decode(FriendsQuery.Data.self, from: missingID)
            Issue.record("Expected a missing id")
        } catch DecodingError.keyNotFound(let key, let context) {
            #expect(key.stringValue == "id")
            #expect(context.codingPath.dropLast().map(\.stringValue) == ["viewer", "friends"])
            #expect(context.codingPath.last?.intValue == 0)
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
            """.utf8,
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
