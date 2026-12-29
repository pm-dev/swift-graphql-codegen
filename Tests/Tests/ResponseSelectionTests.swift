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
    @Test(arguments: [true, false])
    func projectsOnlyTheDiscriminatorSelectedByTheFragment(show: Bool) throws {
        let hero = show
            ? #"{"id":"1","__typename":"Human","name":"Luke","height":1.7}"#
            : #"{"id":"1","__typename":"Human"}"#
        let query = ProjectedCrewQuery(show: show)
        let decoder = JSONDecoder()
        decoder.userInfo[.graphQLResponseDecodingContext] = query.responseDecodingContext
        let data = try decoder.decode(ProjectedCrewQuery.Data.self, from: Data(#"{"heroes":[\#(hero)]}"#.utf8))
        let summary = try #require(data.heroes.first?.fragment(.crewSummary))
        #expect(summary.__typename == (show ? "Human" : nil))
        #expect(try decoder.decode(CrewSummary.self, from: Data(hero.utf8)) == summary)
        #expect(try decoder.decode(CrewSummary.self, from: JSONEncoder().encode(summary)) == summary)
    }

    @Test(arguments: [true, false])
    func nestedFragmentsShareTheConditionalDiscriminator(show: Bool) throws {
        let hero = show ? #"{"__typename":"Human","height":1.7}"# : "{}"
        let decoder = JSONDecoder()
        decoder.userInfo[.graphQLResponseDecodingContext] = ProjectionQuery(show: show).responseDecodingContext
        let json = Data(#"{"heroes":[\#(hero)]}"#.utf8)
        let summary = try decoder.decode(ProjectionQuery.Data.self, from: json).heroes[0].fragment(.heroSummary)
        #expect(summary.fragment(.heroKind).__typename == (show ? "Human" : nil))
        #expect((summary.fragment(.characterMeasurements) != nil) == show)
    }

    @Test
    func skippedFragmentsReturnNilWithAndWithoutADiscriminator() throws {
        let json = Data("""
        {
          "heroes":[{"id":"1"},{"id":"2","__typename":"Human"}],
          "skipped":[{}],
          "typed":[{"__typename":"Human"},{"__typename":"Droid","serialNumber":"R2"}]
        }
        """.utf8)
        let data = try JSONDecoder().decode(SkippedCrewQuery.Data.self, from: json)
        #expect(data.heroes.map(\.id) == ["1", "2"])
        #expect(data.heroes.allSatisfy { $0.companion == nil })
        #expect(data.heroes.allSatisfy { $0.fragment(.crewMember) == nil })
        #expect(data.skipped[0].fragment(.crewMember) == nil)
        #expect(data.typed.allSatisfy { $0.fragment(.crewMember) == nil })
        guard case .other(let human) = data.typed[0], case .droid(let droid) = data.typed[1] else {
            Issue.record("Only the active Droid selection should create an enum case")
            return
        }
        #expect(human.__typename == "Human")
        #expect(droid.serialNumber == "R2")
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
            guard case .post(let post) = data.heroes[0].fragment(.resultDetails)?.result else {
                Issue.record("Expected a post")
                return
            }
            #expect(post.title == "Hello")
        } else {
            #expect(data.heroes[0].fragment(.resultDetails) == nil)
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
        guard case .human(let human) = result.data?.fragment(.roster)?.heroes.first?.fragment(.crewMember) else {
            Issue.record("Expected a human")
            return
        }
        #expect(human.height == 1.7)
    }

    @Test
    func requiresPilotFieldsForSelectedHumanEvenWithoutMarker() throws {
        let decode = GraphQLRequest<ConditionalPilotsQuery>.defaultDecoder
        let missing = Data(#"{"data":{"heroes":[{"__typename":"Human","height":1.7}]}}"#.utf8)
        _ = try decode(ConditionalPilotsQuery(show: false), missing)
        let selected = ConditionalPilotsQuery(show: true)
        do {
            _ = try decode(selected, missing)
            Issue.record("Expected a missing pilot call sign")
        } catch DecodingError.keyNotFound(let key, _) {
            #expect(key.stringValue == "callSign")
        }

        let valid = Data("""
        {"data":{"heroes":[{"__typename":"Human","height":1.7,"callSign":"Red Five"},{"__typename":"Alien"}]}}
        """.utf8)
        guard case .executionResult(let result) = try decode(selected, valid),
              case .human(let human) = result.data?.fragment(.pilotRoster)?.heroes.first else {
            Issue.record("Expected a human pilot")
            return
        }
        #expect(human.callSign == "Red Five")
    }

    @Test(arguments: [true, false])
    func projectsDiscriminatorSelectedOnlyByConditionalFragments(show: Bool) throws {
        let json = show
            ? Data("""
            {"data":{"heroes":[
              {"id":"1","__typename":"Human","name":"Luke","height":1.7},
              {"id":"2","__typename":"Droid","name":"R2"}
            ]}}
            """.utf8)
            : Data(#"{"data":{"heroes":[{"id":"1","__typename":42,"name":false},{"id":"2"}]}}"#.utf8)
        guard case .executionResult(let result) = try GraphQLRequest<OptionalCrewQuery>.defaultDecoder(
            OptionalCrewQuery(show: show),
            json,
        ) else {
            Issue.record("Expected an execution result")
            return
        }
        let heroes = try #require(result.data?.heroes)
        if show {
            guard case .human = heroes.first, case .other = heroes.last else {
                Issue.record("Expected a concrete human and a fallback droid")
                return
            }
        }
        let expectedTypes: [String?] = show ? ["Human", "Droid"] : [nil, nil]
        #expect(heroes.map(\.__typename) == expectedTypes)
        #expect(heroes.map { $0.fragment(.crewKind)?.__typename } == expectedTypes)
        #expect(heroes.map { $0.fragment(.crewMember)?.name } == (show ? ["Luke", "R2"] : [nil, nil]))
    }

    @Test(arguments: [true, false])
    func commonCompanionKeepsItsOwnSpreadConditions(show: Bool) throws {
        let companion = show ? #"{"name":"Leia","id":"1"}"# : #"{"name":"Leia"}"#
        let json = Data(#"{"heroes":[{"__typename":"Human","companion":\#(companion)}]}"#.utf8)
        let decoder = JSONDecoder()
        decoder.userInfo[.graphQLResponseDecodingContext] = SharedCompanionQuery(show: show).responseDecodingContext
        let hero = try decoder.decode(SharedCompanionQuery.Data.self, from: json).heroes[0]
        let shared = hero.fragment(.sharedCharacter)
        #expect(shared.companion.fragment(.identity)?.id == (show ? "1" : nil))
        #expect(shared.companion.fragment(.display)?.name == (show ? "Leia" : nil))
        guard case .human(let human) = shared else {
            Issue.record("Expected Human")
            return
        }
        #expect(human.companion.fragment(.display).name == "Leia")
    }

    @Test(arguments: [true, false])
    func commonCompanionOmitsParentSelectedOnlyByHuman(show: Bool) throws {
        let parent = show ? #"{"id":"1","name":"Leia"}"# : #"{"id":"1"}"#
        let json = Data(#"{"heroes":[{"__typename":"Human","companion":{"parent":\#(parent)}}]}"#.utf8)
        let decoder = JSONDecoder()
        decoder.userInfo[.graphQLResponseDecodingContext] = SharedParentQuery(show: show).responseDecodingContext
        let hero = try decoder.decode(SharedParentQuery.Data.self, from: json).heroes[0]
        #expect(hero.companion.fragment(.parentDetails).parent?.name == (show ? "Leia" : nil))
    }

    @Test(arguments: [true, false])
    func commonResultUsesItsOwnDiscriminatorCondition(show: Bool) throws {
        let result = show ? #"{"__typename":"Post","title":"Hello"}"# : #"{"__typename":"Post"}"#
        let json = Data(#"{"heroes":[{"__typename":"Human","result":\#(result)}]}"#.utf8)
        let decoder = JSONDecoder()
        decoder.userInfo[.graphQLResponseDecodingContext] = SharedResultQuery(show: show).responseDecodingContext
        let hero = try decoder.decode(SharedResultQuery.Data.self, from: json).heroes[0]
        #expect(hero.result.__typename == (show ? "Post" : nil))
    }

    @Test
    func specializesSharedChildrenAndProjectsTheirCommonShape() throws {
        let input = Data("""
        {"heroes":[{"__typename":"Human","companion":{"id":"1","name":"Leia",
                     "contacts":[null,{"id":"3","name":"Han"}],"parent":{"id":"4","name":"Anakin"}}},
                   {"__typename":"Alien","companion":{"id":"2","contacts":[{"id":"5"}]}}]}
        """.utf8)
        let data = try JSONDecoder().decode(HumanCompanionsQuery.Data.self, from: input)
        guard case .human(let human) = data.heroes[0] else {
            Issue.record("Expected a human")
            return
        }
        let contact: String = try #require(human.fragment(.humanDetails).companion.contacts?[1]).name
        #expect(contact == "Han")
        #expect(data.heroes[0].companion.parent?.id == "4")
        #expect(data.heroes[1].companion.contacts?[0]?.id == "5")
        #expect(human.fragment(.humanDetails).companion.contacts?.map { $0?.name } == [nil, "Han"])
        let name: String = human.fragment(.humanDetails).companion.name
        #expect(name == "Leia")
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
        #expect(viewer.fragment(.companionDetails).name == "Leia")
        #expect(viewer.fragment(.summary).fragment(.companionDetails)?.name == (show ? "Leia" : nil))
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
        let names = data.heroes.map { $0.fragment(.pilotName).name }
        #expect(names == (show ? ["Luke", nil, "Chewie", nil] : [nil, nil, nil, nil]))
        guard case .human(let human) = data.heroes[0].fragment(.humanHeight) else {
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
        let data = try JSONDecoder().decode(CrewQuery.Data.self, from: json)
        guard case .human(let human) = data.heroes[0],
              case .human(let member) = data.fragment(.roster).heroes[0],
              case .other(let droid) = data.fragment(.roster).heroes[1] else {
            Issue.record("Expected the fragment to distinguish only Human")
            return
        }
        let pilot: PilotDetails = human.fragment(.pilotDetails)
        let companion: String = pilot.companion.fragment(.companionDetails).name
        #expect(companion == "Leia")
        #expect(data.heroes.map { $0.companion.id } == ["4", "5", "6", "8"])
        #expect(human.companion.pilotName == "Leia")
        #expect(human.companion.fragment(.companionDetails).name == "Leia")
        guard case .other(let alien) = data.heroes[2], case .other(let wookiee) = data.heroes[3] else {
            Issue.record("Expected both unknown types to use the fallback case")
            return
        }
        #expect(alien.fragment(.pilotDetails)?.companion.fragment(.companionDetails).name == "Han")
        #expect(wookiee.fragment(.pilotDetails) == nil)
        #expect(alien.companion.fragment(.companionDetails)?.name == "Han")
        #expect(wookiee.companion.fragment(.companionDetails) == nil)
        #expect(pilot.name == "Luke")
        #expect(pilot.name == member.fragment(.crewMember).name)
        #expect(pilot.name == human.fragment(.characterDetails).name)
        #expect(droid.__typename == "Droid")
        #expect(data.heroes.map { $0.fragment(.pilotDetails)?.callSign } == ["Red Five", nil, "Falcon", nil])
        #expect(data.fragment(.roster).heroes.map { $0.fragment(.crewMember).name } == ["Luke", "R2", "Chewie", "Tarfful"])
        #expect(try JSONDecoder().decode(CrewQuery.Data.self, from: JSONEncoder().encode(data)) == data)
    }

    @Test
    func concreteSelectionsShareFieldsAndRoundTrip() throws {
        let json = Data("""
        {"heroes":[
          {"__typename":"Human","id":"1","name":"Leia","height":1.5},
          {"__typename":"Droid","id":"2","name":"R2","primaryFunction":"Astromech","serialNumber":"42"},
          {"__typename":"Alien","id":"3","name":"E.T."}
        ]}
        """.utf8)
        let data = try JSONDecoder().decode(HeroesQuery.Data.self, from: json)
        #expect(data.heroes.map { $0.fragment(.characterDetails).name } == ["Leia", "R2", "E.T."])
        guard case .human(let human) = data.heroes[0],
              case .droid(let droid) = data.heroes[1],
              case .other(let other) = data.heroes[2] else {
            Issue.record("Unexpected hero cases")
            return
        }
        let height: Swift::Double = human.height
        let fragment: Droid = droid.fragment(.droid)
        #expect(height == 1.5)
        #expect(droid.serialNumber == "42")
        #expect(fragment.name == "R2")
        #expect(data.heroes.map { $0.fragment(.droid) } == [nil, fragment, nil])
        #expect(other.__typename == "Alien")
        let encoded = try JSONEncoder().encode(data)
        #expect(try JSONDecoder().decode(HeroesQuery.Data.self, from: encoded) == data)
    }

    @Test
    func encodesMergedFieldsAndMembership() throws {
        let input = Data(#"{"results":[{"__typename":"Employee","__matchesNamed":"Employee","name":"Ada"}]}"#.utf8)
        let response = try JSONDecoder().decode(SearchQuery.Data.self, from: input)
        #expect(response.results[0].fragment(.label)?.name == "Ada")
        let encoded = try JSONEncoder().encode(response)
        let fields = try JSONDecoder().decode([String: [[String: String]]].self, from: encoded)
        #expect(fields["results"] == [["__typename": "Employee", "__matchesNamed": "Employee", "name": "Ada"]])
        #expect(try JSONDecoder().decode(SearchQuery.Data.self, from: encoded) == response)
    }

    @Test
    func checksOnlyNonNullContactsInSelectedFragments() throws {
        let decoder = JSONDecoder()
        decoder.userInfo[.graphQLResponseDecodingContext] = ConditionalNamesQuery(show: true).responseDecodingContext
        let json = Data(#"{"viewer":{"parent":null,"contacts":[null,{"id":"1","name":"Leia"}]}}"#.utf8)
        let viewer = try decoder.decode(ConditionalNamesQuery.Data.self, from: json).viewer
        let contacts = try #require(viewer.fragment(.names)?.contacts)
        #expect(contacts.map { $0?.name } == [nil, "Leia"])
    }

    @Test
    func requiresEverySelectedFriendName() {
        let decoder = JSONDecoder()
        decoder.userInfo[.graphQLResponseDecodingContext] = FriendListQuery(show: true).responseDecodingContext
        for friend in [#"{"id":"2"}"#, #"{"id":"2","displayName":null}"#] {
            let json = Data("""
            {"viewer":{"friends":[{"id":"1","displayName":"Leia"},\(friend)]}}
            """.utf8)
            #expect(throws: DecodingError.self) { try decoder.decode(FriendListQuery.Data.self, from: json) }
        }
    }

    @Test
    func projectsOnlyTheFriendsSelectedByTheFragment() throws {
        let decoder = JSONDecoder()
        let ids = Data(#"{"viewer":{"friends":[{"id":"1"},{"id":"2"}]}}"#.utf8)
        decoder.userInfo[.graphQLResponseDecodingContext] = FriendListQuery(show: false).responseDecodingContext
        let hidden = try decoder.decode(FriendListQuery.Data.self, from: ids)
        #expect(hidden.viewer.fragment(.friendNames) == nil)

        let skipped = FriendListQuery(show: true, list: .value(false))
        decoder.userInfo[.graphQLResponseDecodingContext] = skipped.responseDecodingContext
        let partial = try decoder.decode(FriendListQuery.Data.self, from: ids)
        let fragment = try #require(partial.viewer.fragment(.friendNames))
        #expect(fragment.friends == nil)
        #expect(partial.viewer.friends.map(\.id) == ["1", "2"])

        let empty = Data(#"{"viewer":{"friends":[]}}"#.utf8)
        let excluded = try decoder.decode(FriendListQuery.Data.self, from: empty)
        #expect(try #require(excluded.viewer.fragment(.friendNames)).friends == nil)

        let names = Data(#"{"viewer":{"friends":[{"id":"1","displayName":"Leia"}]}}"#.utf8)
        decoder.userInfo[.graphQLResponseDecodingContext] = FriendListQuery(show: true).responseDecodingContext
        let included = try decoder.decode(FriendListQuery.Data.self, from: empty)
        #expect(included.viewer.fragment(.friendNames)?.friends?.isEmpty == true)
        let full = try decoder.decode(FriendListQuery.Data.self, from: names)
        #expect(full.viewer.fragment(.friendNames)?.friends?.first?.displayName == "Leia")
    }

    @Test
    func projectsMergedOptionalObjectsAndLists() throws {
        let json = Data(#"{"viewer":{"parent":{"id":"1","name":"Leia"},"contacts":[null,{"id":"2","name":"Han"}]}}"#.utf8)
        let viewer = try JSONDecoder().decode(DirectoryQuery.Data.self, from: json).viewer
        #expect(viewer.fragment(.names).parent?.name == "Leia")
        #expect(viewer.fragment(.identifiers).parent?.id == "1")
        #expect(viewer.fragment(.names).contacts?.map { $0?.name } == [nil, "Han"])
        #expect(viewer.fragment(.identifiers).contacts?.map { $0?.id } == [nil, "2"])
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
        #expect(results.map { $0.fragment(.label)?.name } == ["Leia", nil, "Ada", nil])
        #expect(results.map { $0.fragment(.other)?.__typename } == ["Viewer", nil, nil, "Contractor"])
        let missingName = Data(#"{"results":[{"__typename":"Employee","__matchesNamed":"Employee"}]}"#.utf8)
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(SearchQuery.Data.self, from: missingName)
        }
    }

    @Test
    func decodesMarkerInsideFragmentWithoutOtherFields() throws {
        let json = Data(#"{"results":[{"__matchesNamed_ResultFields":"Employee","name":"Ada"},{}]}"#.utf8)
        let results = try JSONDecoder().decode(IndirectQuery.Data.self, from: json).results
        #expect(results.map { $0.fragment(.resultFields).fragment(.label)?.name } == ["Ada", nil])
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
        #expect(data.heroes.map { $0.companion.fragment(.label)?.name } == ["Ada", nil])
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
        #expect(human.result.fragment(.label)?.name == "Ada")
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
            #expect(data.results.first?.fragment(.label)?.name == (show ? "Ada" : nil))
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
        #expect(item.fragment(.label)?.name == (showLabel ? "Ada" : nil))
        #expect(item.fragment(.kind)?.__typename == (hideKind ? nil : "Employee"))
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
        #expect(data.viewer.fragment(.companionDetails).name == "Leia")
        #expect(data.results.map { $0.fragment(.label)?.name } == ["Ada", nil])
    }

    @Test
    func decodesShadowedFragmentAsItsTopLevelType() throws {
        let json = Data(#"{"viewer":{"avatar":[{"id":"1"}],"__AvatarFragment":"2","name":"Leia"}}"#.utf8)
        let viewer = try JSONDecoder().decode(ShadowedFragmentQuery.Data.self, from: json).viewer
        let fragment: Avatar = viewer.fragment(.avatar)
        #expect(viewer.avatar.first?.id == "1")
        #expect(fragment.name == "Leia")
    }

    @Test
    func decodesFragmentsNamedAfterSwiftScalars() throws {
        let json = Data(#"{"viewer":{"name":"Leia"},"count":7}"#.utf8)
        let result = try JSONDecoder().decode(ShadowedScalarsQuery.Data.self, from: json)
        #expect(result.fragment(.swift).fragment(.string).viewer.name == "Leia")
        #expect(result.fragment(.int).count == 7)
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
        #expect(hidden.data?.viewer.fragment(.companionDetails) == nil)
        #expect(visible.data?.viewer.fragment(.companionDetails)?.name == "Leia")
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
        #expect(hidden.data?.fragment(.basicViewer).viewer.id == "1")
        #expect(hidden.data?.viewer == nil)
        #expect(hidden.data?.other == nil)
        #expect(visible.data?.viewer?.fragment(.companionDetails)?.name == "Leia")
        #expect(visible.data?.other?.fragment(.companionDetails)?.name == "Leia")
    }

    @Test
    func ignoresUnselectedValuesAndDecodesSelectedNullableFields() throws {
        let decoder = JSONDecoder()
        let full = Data(#"{"viewer":{"id":"1","name":"Leia","parent":{"id":"2","name":"Padmé"}}}"#.utf8)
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
        #expect(viewer.parent?.fragment(.companionDetails).name == "Padmé")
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
    func directFieldAndNamedFragmentRespectTheirOwnDirectives(show: Bool, hide: Bool) throws {
        let decoder = JSONDecoder()
        decoder.userInfo[.graphQLResponseDecodingContext] = SharedNameQuery(show: show, hide: hide).responseDecodingContext
        let payload = show || !hide ? #"{"id":"1","displayName":"Leia"}"# : #"{"id":"1"}"#
        let json = Data(#"{"viewer":{"friends":[\#(payload)]}}"#.utf8)
        let response = try decoder.decode(SharedNameQuery.Data.self, from: json)
        let friend = response.viewer.friends[0]
        #expect(friend.displayName == (hide ? nil : "Leia"))
        #expect(friend.fragment(.friendName)?.displayName == (show ? "Leia" : nil))

        let encoded = try JSONEncoder().encode(response)
        #expect(try decoder.decode(SharedNameQuery.Data.self, from: encoded) == response)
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
        #expect(human.companion.fragment(.companionDetails).name == "Leia")
        #expect(result.heroes.map { $0.companion.id } == ["1", "2"])
    }

    @Test
    func decodesDeprecatedFieldAlongsideFragment() throws {
        let json = #"{"container":"legacy","value":"DEADBEEF-0000-4000-8000-000000000000"}"#
        let response = try JSONDecoder().decode(ValueQuery.Data.self, from: Data(json.utf8))
        @diagnose(DeprecatedDeclaration, as: ignored)
        let oldValue = response.fragment(.legacyValue).container

        #expect(oldValue == "legacy")
    }

    @Test(arguments: [true, false], [true, false])
    func projectsNestedConditionalFragmentsAcrossFiles(show: Bool, list: Bool) throws {
        let decoder = JSONDecoder()
        decoder.userInfo[.graphQLResponseDecodingContext] = CrossFileNamesQuery(show: show, list: .value(list))
            .responseDecodingContext
        let friend = show && list ? #"{"id":"2","displayName":"Leia"}"# : #"{"id":"2"}"#
        let bytes = Data(#"{"viewer":{"id":"1","friends":[\#(friend)]}}"#.utf8)
        let data = try decoder.decode(CrossFileNamesQuery.Data.self, from: bytes)
        let restored = try decoder.decode(CrossFileNamesQuery.Data.self, from: JSONEncoder().encode(data))
        let names = restored.viewer.fragment(.sharedNames).fragment(.friendNames)
        #expect((names != nil) == show)
        #expect(names?.friends?.map(\.displayName) == (show && list ? ["Leia"] : nil))
        #expect(restored == data)
    }
}
