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
        let name = source.trimmingPrefix(unchecked).withoutSwiftModulePrefix
        let type = StandardLibraryType(rawValue: String(name))
        self.type = source.hasPrefix(unchecked) && type != .sendable ? nil : type
    }
}

extension Sequence where Element == String {
    var includesEncodable: Bool {
        contains { SwiftConformanceName(source: $0).includesEncodable }
    }

    var includesDecodable: Bool {
        contains { SwiftConformanceName(source: $0).includesDecodable }
    }
}
