// @generated

struct NodeQuery: GraphQLQuery {

    static let operationName: String? = "Node"

    static let document = #"""
    query Node($state: State!) {
      node(state: $state) {
        __typename
        ...person
        ...service
      }
    }
    fragment person on Person {
      ...entityFields
      email
    }
    fragment service on Service {
      ...entityFields
      purpose
      owner
    }
    fragment entityFields on Entity {
      id
      name
    }
    """#

    static let operationIdentifier = computeOperationIdentifier(for: document)

    let variables: Variables

    let extensions: [String: AnyEncodable]?

    init(
        state: State,
        extensions: [String: AnyEncodable]? = nil
    ) {
        self.variables = Variables(
            state: state
        )
        self.extensions = extensions
    }

    struct Variables: Encodable, Sendable {

        let state: State
    }

    struct Data: Decodable, Sendable, Hashable {

        let node: Node

        struct Node: Decodable, Sendable, Hashable {

            let __typename: String

            let __person: Person?

            let __service: Service?
        }
    }
}

struct Person: Decodable, Sendable, Hashable {

    var __entityFields: EntityFields

    var email: String
}

struct Service: Decodable, Sendable, Hashable {

    var __entityFields: EntityFields

    var purpose: String?

    var owner: String?
}

struct EntityFields: Decodable, Sendable, Hashable {

    var id: ID

    var name: String
}

// MARK: - Codable

extension NodeQuery.Data.Node {
    init(from decoder: Decoder) throws {
        enum CodingKeys: CodingKey {
            case __typename
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.__typename = try container.decode(String.self, forKey: .__typename)
        self.__person = __typename == "Person" ? try Person(from: decoder) : nil
        self.__service = __typename == "Service" ? try Service(from: decoder) : nil
    }
}

extension Person {
    init(from decoder: Decoder) throws {
        enum CodingKeys: CodingKey {
            case email
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.email = try container.decode(String.self, forKey: .email)
        self.__entityFields = try EntityFields(from: decoder)
    }
}

extension Service {
    init(from decoder: Decoder) throws {
        enum CodingKeys: CodingKey {
            case purpose
            case owner
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.purpose = try container.decode(String?.self, forKey: .purpose)
        self.owner = try container.decode(String?.self, forKey: .owner)
        self.__entityFields = try EntityFields(from: decoder)
    }
}
