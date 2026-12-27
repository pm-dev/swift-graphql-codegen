import Foundation

typealias SwiftExtensionVisitor = (_ type: String, _ destination: URL?, _ members: [String]) -> Void

protocol SwiftTypeBuildable {
    func forEachExtension(prefix: String, _ visit: SwiftExtensionVisitor)
    func build(configuration: Configuration) -> [String]
}

extension SwiftTypeBuildable {
    func forEachExtension(prefix _: String, _: SwiftExtensionVisitor) {}
}
