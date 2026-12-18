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

            var __typename: String {
                switch self {
                case .jedi(let value): value.__typename
                case .droid(let value): value.__typename
                case .other(let value): value.__typename
                }
            }

            var __asJedi: __JediFragment? {
                guard case .jedi(let value) = self else { return nil }
                return value.__asJedi
            }

            var __asCharacter: Character? {
                switch self {
                case .jedi(let value): value.__asCharacter
                case .droid(let value): value.__asCharacter
                case .other: nil
                }
            }

            var __asDroid: __DroidFragment? {
                guard case .droid(let value) = self else { return nil }
                return value.__asDroid
            }

            struct Jedi: Decodable, Sendable, Hashable {
                let id: ID
                let name: String
                let lightSaberColor: String

                var __typename: String { "Jedi" }
                var __asJedi: __JediFragment { .init(id: id, name: name, lightSaberColor: lightSaberColor) }
                var __asCharacter: Character { .init(id: id, name: name) }
            }

            struct Droid: Decodable, Sendable, Hashable {
                let id: ID
                let name: String
                let primaryFunction: String?
                let `operator`: String?

                var __typename: String { "Droid" }
                var __asCharacter: Character { .init(id: id, name: name) }
                var __asDroid: __DroidFragment {
                    .init(id: id, name: name, primaryFunction: primaryFunction, operator: `operator`)
                }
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

    var __asCharacter: Character { .init(id: id, name: name) }
}

typealias __JediFragment = Jedi

struct Droid: Decodable, Sendable, Hashable {
    var id: ID
    var name: String
    var primaryFunction: String?
    var `operator`: String?

    var __asCharacter: Character { .init(id: id, name: name) }
}

typealias __DroidFragment = Droid

struct Character: Decodable, Sendable, Hashable {
    var id: ID
    var name: String
}

extension HeroQuery.Data.Hero {
    private enum CodingKeys: CodingKey { case __typename }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let typename = try container.decode(String.self, forKey: .__typename)
        switch typename {
        case "Jedi": self = .jedi(try .init(from: decoder))
        case "Droid": self = .droid(try .init(from: decoder))
        default: self = .other(.init(__typename: typename))
        }
    }
}
