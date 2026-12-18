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

        struct Hero: Decodable, Sendable, Hashable {

            let __typename: String

            let __jedi: Jedi?

            let __droid: Droid?
        }
    }
}

struct Jedi: Decodable, Sendable, Hashable {

    var __character: Character

    var lightSaberColor: String
}

struct Droid: Decodable, Sendable, Hashable {

    var __character: Character

    var primaryFunction: String?

    var `operator`: String?
}

struct Character: Decodable, Sendable, Hashable {

    var id: ID

    var name: String
}

// MARK: - Codable

extension HeroQuery.Data.Hero {
    init(from decoder: Decoder) throws {
        enum CodingKeys: CodingKey {
            case __typename
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.__typename = try container.decode(String.self, forKey: .__typename)
        self.__jedi = __typename == "Jedi" ? try Jedi(from: decoder) : nil
        self.__droid = __typename == "Droid" ? try Droid(from: decoder) : nil
    }
}

extension Jedi {
    init(from decoder: Decoder) throws {
        enum CodingKeys: CodingKey {
            case lightSaberColor
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.lightSaberColor = try container.decode(String.self, forKey: .lightSaberColor)
        self.__character = try Character(from: decoder)
    }
}

extension Droid {
    init(from decoder: Decoder) throws {
        enum CodingKeys: CodingKey {
            case primaryFunction
            case `operator`
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.primaryFunction = try container.decode(String?.self, forKey: .primaryFunction)
        self.`operator` = try container.decode(String?.self, forKey: .`operator`)
        self.__character = try Character(from: decoder)
    }
}
