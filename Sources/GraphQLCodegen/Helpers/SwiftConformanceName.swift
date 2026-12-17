struct SwiftConformanceName {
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
        var name = source.trimmingPrefix(unchecked)
        for prefix in ["Swift.", "Swift::"] where name.hasPrefix(prefix) {
            name.removeFirst(prefix.count)
            break
        }
        let type = StandardLibraryType(rawValue: String(name))
        self.type = source.hasPrefix(unchecked) && type != .sendable ? nil : type
    }
}
