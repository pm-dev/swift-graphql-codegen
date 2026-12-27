extension String {
    var capitalizedFirst: String {
        prefix(1).capitalized + dropFirst()
    }

    var lowercasedFirst: String {
        prefix(1).lowercased() + dropFirst()
    }

    subscript(utf16Range range: Range<Int>) -> Substring {
        self[
            String.Index(utf16Offset: range.lowerBound, in: self) ..<
                String.Index(utf16Offset: range.upperBound, in: self),
        ]
    }
}

extension Substring {
    var withoutSwiftModulePrefix: Substring {
        for prefix in ["Swift.", "Swift::"] where hasPrefix(prefix) {
            return dropFirst(prefix.count)
        }
        return self
    }
}
