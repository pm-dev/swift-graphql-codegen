// @generated
import GraphQL

struct HeroQuery: GraphQLQuery {

    static let operationName: String? = "Hero"

    static let document = #"""
    query Hero($episode: Episode!) {
      hero(episode: $episode) {
        __typename
        ...jedi
        ...droid
      }
    }
    fragment jedi on Jedi {
      ...character
      lightSaberColor
    }
    fragment droid on Droid {
      ...character
      primaryFunction
      operator
    }
    fragment character on Character {
      id
      name
    }
    """#

    static let operationIdentifier = "b677ac6b774c2f737e77bbc61b9f12e8337d5eb86231eba2010da1396c50fae5"

    let variables: Variables

    let extensions: [String: AnyEncodable]?

    init(
        episode: Episode,
        extensions: [String: AnyEncodable]? = nil
    ) {
        self.variables = Variables(
            episode: episode
        )
        self.extensions = extensions
    }

    struct Variables: Encodable, Sendable {

        let episode: Episode
    }

    struct Data: Decodable, Sendable, Hashable {

        let hero: Hero

        enum Hero: Decodable, Sendable, Hashable {
            case jedi(Jedi)
            case droid(Droid)
            case other(Other)

            var __typename: String { __get(\.__typename, \.__typename, \.__typename) }

            var id: ID? { __get(\.id, \.id, { _ in nil }) }

            var name: String? { __get(\.name, \.name, { _ in nil }) }

            var lightSaberColor: String? { __get(\.lightSaberColor, { _ in nil }, { _ in nil }) }

            var primaryFunction: String? { __get({ _ in nil }, \.primaryFunction, { _ in nil }) }

            var `operator`: String? { __get({ _ in nil }, \.`operator`, { _ in nil }) }

            struct Jedi: Decodable, Sendable, Hashable {

                var __typename: String { "Jedi" }

                let id: ID

                let name: String

                let lightSaberColor: String
            }

            struct Droid: Decodable, Sendable, Hashable {

                var __typename: String { "Droid" }

                let id: ID

                let name: String

                let primaryFunction: String?

                let `operator`: String?
            }

            struct Other: Decodable, Sendable, Hashable {

                let __typename: String
            }
        }
    }
}

struct Jedi: Decodable, Sendable, Hashable {

    var id: ID

    var name: String

    var lightSaberColor: String
}

typealias __JediFragment = Jedi

struct Droid: Decodable, Sendable, Hashable {

    var id: ID

    var name: String

    var primaryFunction: String?

    var `operator`: String?
}

typealias __DroidFragment = Droid

struct Character: Decodable, Sendable, Hashable {

    var id: ID

    var name: String
}

// MARK: - Fragment projections

extension HeroQuery.Data.Hero {
    var __asJedi: __JediFragment? { __get(\.__asJedi, { _ in nil }, { _ in nil }) }

    var __asCharacter: Character? { __get(\.__asCharacter, \.__asCharacter, { _ in nil }) }

    var __asDroid: __DroidFragment? { __get({ _ in nil }, \.__asDroid, { _ in nil }) }
}

extension HeroQuery.Data.Hero.Jedi {
    var __asJedi: __JediFragment {
        return .init(
            id: self.id,
            name: self.name,
            lightSaberColor: self.lightSaberColor
        )
    }

    var __asCharacter: Character {
        return .init(
            id: self.id,
            name: self.name
        )
    }
}

extension HeroQuery.Data.Hero.Droid {
    var __asCharacter: Character {
        return .init(
            id: self.id,
            name: self.name
        )
    }

    var __asDroid: __DroidFragment {
        return .init(
            id: self.id,
            name: self.name,
            primaryFunction: self.primaryFunction,
            `operator`: self.`operator`
        )
    }
}

extension Jedi {
    var __asCharacter: Character {
        return .init(
            id: self.id,
            name: self.name
        )
    }
}

extension Droid {
    var __asCharacter: Character {
        return .init(
            id: self.id,
            name: self.name
        )
    }
}

// MARK: - Property access

extension HeroQuery.Data.Hero {
    private func __get<__Value>(_ getJedi: (Jedi) -> __Value, _ getDroid: (Droid) -> __Value, _ getOther: (Other) -> __Value) -> __Value {
        switch self {
        case .jedi(let value): getJedi(value)
        case .droid(let value): getDroid(value)
        case .other(let value): getOther(value)
        }
    }
}

// MARK: - Codable

extension HeroQuery.Data.Hero {
    private enum CodingKeys: CodingKey { case __typename }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(String.self, forKey: .__typename) {
        case "Jedi": self = .jedi(try .init(from: decoder))
        case "Droid": self = .droid(try .init(from: decoder))
        default: self = .other(try .init(from: decoder))
        }
    }
}
