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

    init(source: String) {
        let unchecked = "@unchecked "
        let name = source.trimmingPrefix(unchecked).withoutSwiftModulePrefix
        let type = StandardLibraryType(rawValue: String(name))
        self.type = source.hasPrefix(unchecked) && type != .sendable ? nil : type
    }
}

extension Sequence where Element == String {
    var includesSendable: Bool {
        contains { SwiftConformanceName(source: $0).includesSendable }
    }

    var includesEncodable: Bool {
        contains { SwiftConformanceName(source: $0).includesEncodable }
    }

    var includesDecodable: Bool {
        contains { SwiftConformanceName(source: $0).includesDecodable }
    }
}
