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

        enum Node: Decodable, Sendable, Hashable {
            case person(Person)
            case service(Service)
            case other(Other)

            var __typename: String { __get(\.__typename, \.__typename, \.__typename) }

            var id: ID? { __get(\.id, \.id, { _ in nil }) }

            var name: String? { __get(\.name, \.name, { _ in nil }) }

            var email: String? { __get(\.email, { _ in nil }, { _ in nil }) }

            var purpose: String? { __get({ _ in nil }, \.purpose, { _ in nil }) }

            var owner: String? { __get({ _ in nil }, \.owner, { _ in nil }) }

            struct Person: Decodable, Sendable, Hashable {

                var __typename: String { "Person" }

                let id: ID

                let name: String

                let email: String
            }

            struct Service: Decodable, Sendable, Hashable {

                var __typename: String { "Service" }

                let id: ID

                let name: String

                let purpose: String?

                let owner: String?
            }

            struct Other: Decodable, Sendable, Hashable {

                let __typename: String
            }
        }
    }
}

struct Person: Decodable, Sendable, Hashable {

    var id: ID

    var name: String

    var email: String
}

typealias __PersonFragment = Person

struct Service: Decodable, Sendable, Hashable {

    var id: ID

    var name: String

    var purpose: String?

    var owner: String?
}

typealias __ServiceFragment = Service

struct EntityFields: Decodable, Sendable, Hashable {

    var id: ID

    var name: String
}

// MARK: - Fragment projections

extension NodeQuery.Data.Node {
    var __asPerson: __PersonFragment? { __get(\.__asPerson, { _ in nil }, { _ in nil }) }

    var __asEntityFields: EntityFields? { __get(\.__asEntityFields, \.__asEntityFields, { _ in nil }) }

    var __asService: __ServiceFragment? { __get({ _ in nil }, \.__asService, { _ in nil }) }
}

extension NodeQuery.Data.Node.Person {
    var __asPerson: __PersonFragment {
        return .init(
            id: self.id,
            name: self.name,
            email: self.email
        )
    }

    var __asEntityFields: EntityFields {
        return .init(
            id: self.id,
            name: self.name
        )
    }
}

extension NodeQuery.Data.Node.Service {
    var __asEntityFields: EntityFields {
        return .init(
            id: self.id,
            name: self.name
        )
    }

    var __asService: __ServiceFragment {
        return .init(
            id: self.id,
            name: self.name,
            purpose: self.purpose,
            owner: self.owner
        )
    }
}

extension Person {
    var __asEntityFields: EntityFields {
        return .init(
            id: self.id,
            name: self.name
        )
    }
}

extension Service {
    var __asEntityFields: EntityFields {
        return .init(
            id: self.id,
            name: self.name
        )
    }
}

// MARK: - Property access

extension NodeQuery.Data.Node {
    private func __get<__Value>(_ getPerson: (Person) -> __Value, _ getService: (Service) -> __Value, _ getOther: (Other) -> __Value) -> __Value {
        switch self {
        case .person(let value): getPerson(value)
        case .service(let value): getService(value)
        case .other(let value): getOther(value)
        }
    }
}

// MARK: - Codable

extension NodeQuery.Data.Node {
    private enum CodingKeys: CodingKey { case __typename }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(String.self, forKey: .__typename) {
        case "Person": self = .person(try .init(from: decoder))
        case "Service": self = .service(try .init(from: decoder))
        default: self = .other(try .init(from: decoder))
        }
    }
}
