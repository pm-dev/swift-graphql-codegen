// @generated
import GraphQL

struct FavoriteEpisodeChangedSubscription: GraphQLSubscription {

    static let operationName: String? = "FavoriteEpisodeChanged"

    static let document = #"""
    subscription FavoriteEpisodeChanged {
      favoriteEpisodeChanged
    }
    """#

    static let operationIdentifier = "fcf313df109f1059bc0a5b669b57656dab459d2b172b80f54c0f7f8c8eb2d633"

    let variables: Never? = nil

    let extensions: [String: AnyEncodable]?

    init(extensions: [String: AnyEncodable]? = nil) {
        self.extensions = extensions
    }

    struct Data: Decodable, Sendable, Hashable {

        let favoriteEpisodeChanged: GraphQLEnum<Episode>
    }
}
