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

            let __hasJedi: Bool

            let __hasCharacter: Bool

            let id: ID?

            let name: String?

            let lightSaberColor: String?

            let __hasDroid: Bool

            let primaryFunction: String?

            let `operator`: String?
        }
    }
}

struct Jedi: Decodable, Sendable, Hashable {

    var id: ID

    var name: String

    var lightSaberColor: String
}

struct Droid: Decodable, Sendable, Hashable {

    var id: ID

    var name: String

    var primaryFunction: String?

    var `operator`: String?
}

struct Character: Decodable, Sendable, Hashable {

    var id: ID

    var name: String
}

// MARK: - Fragment projections

extension HeroQuery.Data.Hero {
    var __asJedi: Jedi? {
        guard __hasJedi else { return nil }
        func required<T>(_ value: T?) throws -> T {
            guard let value else { throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Missing field")) }
            return value
        }
        return try? .init(
            id: required(self.id),
            name: required(self.name),
            lightSaberColor: required(self.lightSaberColor)
        )
    }

    var __asCharacter: Character? {
        guard __hasCharacter else { return nil }
        func required<T>(_ value: T?) throws -> T {
            guard let value else { throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Missing field")) }
            return value
        }
        return try? .init(
            id: required(self.id),
            name: required(self.name)
        )
    }

    var __asDroid: Droid? {
        guard __hasDroid else { return nil }
        func required<T>(_ value: T?) throws -> T {
            guard let value else { throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Missing field")) }
            return value
        }
        return try? .init(
            id: required(self.id),
            name: required(self.name),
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

// MARK: - Codable

extension HeroQuery.Data.Hero {
    init(from decoder: Decoder) throws {
        enum CodingKeys: CodingKey {
            case __typename
            case id
            case name
            case lightSaberColor
            case primaryFunction
            case `operator`
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.__typename = try container.decode(String.self, forKey: .__typename)
        self.id = try container.decodeIfPresent(ID.self, forKey: .id)
        self.name = try container.decodeIfPresent(String.self, forKey: .name)
        self.lightSaberColor = try container.decodeIfPresent(String.self, forKey: .lightSaberColor)
        self.primaryFunction = try container.decodeIfPresent(String.self, forKey: .primaryFunction)
        self.`operator` = try container.decodeIfPresent(String.self, forKey: .`operator`)
        self.__hasJedi = __typename == "Jedi"
        self.__hasCharacter = (__typename == "Jedi" || __typename == "Droid")
        self.__hasDroid = __typename == "Droid"
        if __hasJedi, __asJedi == nil { throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Missing required fields for ...jedi")) }
        if __hasCharacter, __asCharacter == nil { throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Missing required fields for ...character")) }
        if __hasDroid, __asDroid == nil { throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Missing required fields for ...droid")) }
    }
}
