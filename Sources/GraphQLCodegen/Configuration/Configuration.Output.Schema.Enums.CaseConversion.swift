extension Configuration.Output.Schema.Enums {
    /// Converts GraphQL enum values to Swift case names while preserving raw values.
    /// For example, `.conversion(from: .macro, to: .lowerCamel)` maps `NORTH_WEST` to `northWest`.
    public struct CaseConversion: Sendable {
        public static func conversion(from: Case, to: Case) -> CaseConversion {
            CaseConversion(
                from: from,
                to: to,
            )
        }

        public var from: Case
        public var to: Case

        func convert(_ value: String) -> String {
            let words = from.words(in: value)
            switch to {
            case .lowerCamel:
                guard let first = words.first else { return "" }
                var result = first.lowercased()
                for word in words.dropFirst() {
                    result += word.prefix(1).uppercased()
                    result += word.dropFirst().lowercased()
                }
                return result
            case .macro:
                return words.map { $0.uppercased() }.joined(separator: "_")
            }
        }
    }
}

extension Configuration.Output.Schema.Enums.CaseConversion.Case {
    fileprivate func words(in value: String) -> [Substring] {
        switch self {
        case .lowerCamel:
            var words: [Substring] = []
            var wordStart = value.startIndex
            for index in value.indices.dropFirst() where value[index].isUppercase {
                words.append(value[wordStart..<index])
                wordStart = index
            }
            words.append(value[wordStart...])
            return words.filter { !$0.isEmpty }
        case .macro:
            return value.split(separator: "_")
        }
    }
}
