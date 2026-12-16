// @generated

struct DefaultsInput: Encodable, Hashable, Sendable {

    let required: GraphQLHasDefault<Int>

    @available(*, deprecated, message: "No longer supported")
    let optional: GraphQLNullable<Int>?

    @available(*, deprecated, message: "")
    let list: GraphQLHasDefault<[GraphQLNullable<Int>?]>

    @diagnose(DeprecatedDeclaration, as: ignored)
    init(
        required: GraphQLHasDefault<Int> = .useDefault /* 1 */,
        optional: GraphQLNullable<Int>? = nil /* 2 */,
        list: GraphQLHasDefault<[GraphQLNullable<Int>?]> = .useDefault /* [1] */
    ) {
        self.required = required
        self.optional = optional
        self.list = list
    }
}
