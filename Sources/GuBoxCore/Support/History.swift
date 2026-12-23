/// Fixed-size, oldest-first history of samples for graphs.
public struct History<Element: Sendable>: Sendable {
    public let capacity: Int
    public private(set) var values: [Element]

    public init(capacity: Int) {
        precondition(capacity > 0, "History capacity must be positive")
        self.capacity = capacity
        self.values = []
        self.values.reserveCapacity(capacity)
    }

    public mutating func append(_ value: Element) {
        if values.count == capacity {
            values.removeFirst()
        }
        values.append(value)
    }

    public var latest: Element? { values.last }
}

extension History: Equatable where Element: Equatable {}
