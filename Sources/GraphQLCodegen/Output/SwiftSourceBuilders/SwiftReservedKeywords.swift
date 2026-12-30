enum SwiftIdentifierRole {
    case name
    case argumentLabel
    case member(prefix: String)
}

func identifier(_ name: String, as role: SwiftIdentifierRole = .name) -> String {
    switch role {
    case .name:
        swiftReservedKeywords.contains(name) ? "`\(name)`" : name
    case .argumentLabel:
        // Swift accepts keywords as argument labels except for these two spellings.
        name == "_" || name == "inout" ? identifier(name) : name
    case .member(let prefix):
        // An unqualified `self` always refers to the enclosing instance.
        (prefix.isEmpty && name == "self" ? "self." : prefix) + identifier(name)
    }
}

private let swiftReservedKeywords: Set = [
    "_",
    "Any",
    "Protocol",
    "Self",
    "Type",
    "as",
    "associatedtype",
    "break",
    "case",
    "catch",
    "class",
    "continue",
    "defer",
    "deinit",
    "default",
    "do",
    "else",
    "enum",
    "extension",
    "fallthrough",
    "false",
    "fileprivate",
    "for",
    "func",
    "guard",
    "if",
    "import",
    "in",
    "init",
    "inout",
    "internal",
    "is",
    "let",
    "nil",
    "open",
    "operator",
    "precedencegroup",
    "private",
    "protocol",
    "public",
    "repeat",
    "rethrows",
    "return",
    "self",
    "static",
    "struct",
    "subscript",
    "super",
    "switch",
    "throw",
    "throws",
    "true",
    "try",
    "typealias",
    "var",
    "where",
    "while",
]
