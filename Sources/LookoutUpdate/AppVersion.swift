/// A dotted version such as 0.2.0. Missing parts count as zero, so 1.2 equals 1.2.0.
public struct AppVersion: Comparable, Sendable, CustomStringConvertible {
    public let description: String
    private let parts: [Int]

    public init?(_ text: String) {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard !parts.isEmpty, parts.allSatisfy({ ($0 ?? -1) >= 0 }) else { return nil }
        self.parts = parts.compactMap(\.self)
        description = text
    }

    private func part(_ index: Int) -> Int {
        index < parts.count ? parts[index] : 0
    }

    public static func == (lhs: AppVersion, rhs: AppVersion) -> Bool {
        !(lhs < rhs) && !(rhs < lhs)
    }

    public static func < (lhs: AppVersion, rhs: AppVersion) -> Bool {
        for index in 0..<max(lhs.parts.count, rhs.parts.count) where lhs.part(index) != rhs.part(index) {
            return lhs.part(index) < rhs.part(index)
        }
        return false
    }
}
