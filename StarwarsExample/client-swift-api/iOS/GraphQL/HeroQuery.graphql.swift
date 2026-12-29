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
        self.variables = .init(
            episode: episode
        )
        self.extensions = extensions
    }

    struct Variables: Encodable, Sendable {

        let episode: Episode
    }

    struct Data: Codable, Sendable, Hashable {
        let hero: Hero

        enum Hero: Codable, Sendable, Hashable {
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

            func fragment(_: __JediFragment.Key) -> __JediFragment? {
                guard case .jedi(let value) = self else { return nil }
                return value.fragment(.jedi)
            }

            func fragment(_: Character.Key) -> Character? {
                switch self {
                case .jedi(let value): value.fragment(.character)
                case .droid(let value): value.fragment(.character)
                case .other: nil
                }
            }

            func fragment(_: __DroidFragment.Key) -> __DroidFragment? {
                guard case .droid(let value) = self else { return nil }
                return value.fragment(.droid)
            }

            struct Jedi: Codable, Sendable, Hashable {
                fileprivate let id: ID
                fileprivate let name: String
                fileprivate let lightSaberColor: String

                var __typename: String { "Jedi" }
                func fragment(_: __JediFragment.Key) -> __JediFragment {
                    .init(id: id, name: name, lightSaberColor: lightSaberColor)
                }
                func fragment(_: Character.Key) -> Character { .init(id: id, name: name) }
            }

            struct Droid: Codable, Sendable, Hashable {
                fileprivate let id: ID
                fileprivate let name: String
                fileprivate let primaryFunction: String?
                fileprivate let `operator`: String?

                var __typename: String { "Droid" }
                func fragment(_: Character.Key) -> Character { .init(id: id, name: name) }
                func fragment(_: __DroidFragment.Key) -> __DroidFragment {
                    .init(id: id, name: name, primaryFunction: primaryFunction, operator: `operator`)
                }
            }

            struct Other: Codable, Sendable, Hashable {
                let __typename: String
            }
        }
    }
}

struct Jedi: Codable, Sendable, Hashable {
    fileprivate let id: ID
    fileprivate let name: String
    let lightSaberColor: String

    func fragment(_: Character.Key) -> Character { .init(id: id, name: name) }

    enum Key { case jedi }
}

typealias __JediFragment = Jedi

struct Droid: Codable, Sendable, Hashable {
    fileprivate let id: ID
    fileprivate let name: String
    let primaryFunction: String?
    let `operator`: String?

    func fragment(_: Character.Key) -> Character { .init(id: id, name: name) }

    enum Key { case droid }
}

typealias __DroidFragment = Droid

struct Character: Codable, Sendable, Hashable {
    let id: ID
    let name: String

    enum Key { case character }
}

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

    func encode(to encoder: Encoder) throws {
        switch self {
        case .jedi(let value):
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(value.__typename, forKey: .__typename)
            try value.encode(to: encoder)
        case .droid(let value):
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(value.__typename, forKey: .__typename)
            try value.encode(to: encoder)
        case .other(let value):
            try value.encode(to: encoder)
        }
    }
}
