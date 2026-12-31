func identifier(_ name: String) -> String {
    swiftReservedKeywords.contains(name) ? "`\(name)`" : name
}

func argumentLabel(_ name: String) -> String {
    // An unescaped _ omits the label, and Swift reserves inout even in argument lists.
    name == "_" || name == "inout" ? identifier(name) : name
}

func memberReference(_ name: String, prefix: String = "") -> String {
    // An unqualified `self` always refers to the enclosing instance.
    let qualifier = prefix.isEmpty && name == "self" ? "self." : prefix
    return qualifier + identifier(name)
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
