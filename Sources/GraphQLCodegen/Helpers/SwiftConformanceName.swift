struct SwiftConformanceName {
    private let name: Substring
    private let modifier: String
    private let type: StandardLibraryType?

    var includesCaseIterable: Bool {
        type == .caseIterable
    }

    var includesDecodable: Bool {
        type == .decodable || type == .codable
    }

    var includesEncodable: Bool {
        type == .encodable || type == .codable
    }

    var includesSendable: Bool {
        type == .sendable
    }

    var usesCodingKeys: Bool {
        includesEncodable || includesDecodable
    }

    init(source: String) {
        let unchecked = "@unchecked "
        self.modifier = source.hasPrefix(unchecked) ? unchecked : ""
        self.name = source.dropFirst(modifier.count)
        let type = StandardLibraryType(rawValue: String(name.withoutSwiftModulePrefix))
        self.type = !modifier.isEmpty && type != .sendable ? nil : type
    }

    func rendered(using types: SwiftTypeNames) -> String {
        guard let type, name == type.rawValue else { return modifier + name }
        return modifier + types[type]
    }
}
