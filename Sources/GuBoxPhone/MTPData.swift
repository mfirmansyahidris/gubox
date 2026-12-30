import Foundation

/// Reads the values MTP packs together, all little-endian. Throws when the data ends too soon.
struct MTPReader {
    private let data: Data
    private var offset: Int

    init(_ data: Data, at offset: Int = 0) {
        self.data = data
        self.offset = data.startIndex + offset
    }

    mutating func number<T: FixedWidthInteger & UnsignedInteger>(_ type: T.Type = T.self) throws -> T {
        let size = MemoryLayout<T>.size
        try need(size)
        defer { offset += size }
        return (0..<size).reduce(0) { $0 | T(data[offset + $1]) << T(8 * $1) }
    }

    mutating func text() throws -> String {
        let count = Int(try number(UInt8.self))
        var units: [UInt16] = []
        for _ in 0..<count { units.append(try number()) }
        if units.last == 0 { units.removeLast() }
        return String(decoding: units, as: UTF16.self)
    }

    mutating func list<T: FixedWidthInteger & UnsignedInteger>(_ type: T.Type = T.self) throws -> [T] {
        let count = Int(try number(UInt32.self))
        try need(count * MemoryLayout<T>.size)
        return try (0..<count).map { _ in try number() }
    }

    /// A property's value, by its MTP data type. Nil for types that names, sizes and dates don't use.
    mutating func value(type: UInt16) throws -> MTPValue? {
        switch type {
        case 0x0001, 0x0002: .number(UInt64(try number(UInt8.self)))
        case 0x0003, 0x0004: .number(UInt64(try number(UInt16.self)))
        case 0x0005, 0x0006: .number(UInt64(try number(UInt32.self)))
        case 0x0007, 0x0008: .number(try number())
        case 0xFFFF: .text(try text())
        default: nil
        }
    }

    private func need(_ count: Int) throws {
        guard count >= 0, offset + count <= data.endIndex else { throw PhoneError.lost }
    }
}

enum MTPValue: Equatable {
    case number(UInt64)
    case text(String)
}

extension Data {
    mutating func add<T: FixedWidthInteger>(_ number: T) {
        Swift.withUnsafeBytes(of: number.littleEndian) { append(contentsOf: $0) }
    }

    /// At most 254 characters and the closing zero, as MTP counts them in one byte.
    mutating func add(text: String) {
        guard !text.isEmpty else { return append(0) }
        let units = Array(text.utf16.prefix(254)) + [0]
        append(UInt8(units.count))
        units.forEach { add($0) }
    }
}

/// MTP writes dates as 20261230T101500, in the phone's own time, sometimes with a time zone behind it.
enum MTPDate {
    /// Not a DateFormatter: a folder can have thousands of files.
    static func date(_ text: String) -> Date? {
        let digits = Array(text.utf8.prefix(15))
        guard digits.count == 15, digits[8] == UInt8(ascii: "T") else { return nil }
        func number(_ range: Range<Int>) -> Int32? { Int32(String(decoding: digits[range], as: UTF8.self)) }
        guard let year = number(0..<4), let month = number(4..<6), let day = number(6..<8),
              let hour = number(9..<11), let minute = number(11..<13), let second = number(13..<15) else { return nil }
        var parts = tm()
        (parts.tm_year, parts.tm_mon, parts.tm_mday) = (year - 1900, month - 1, day)
        (parts.tm_hour, parts.tm_min, parts.tm_sec, parts.tm_isdst) = (hour, minute, second, -1)
        let seconds = mktime(&parts)
        return seconds == -1 ? nil : Date(timeIntervalSince1970: TimeInterval(seconds))
    }

    static func text(_ date: Date) -> String {
        var seconds = time_t(date.timeIntervalSince1970), parts = tm()
        localtime_r(&seconds, &parts)
        return String(format: "%04d%02d%02dT%02d%02d%02d", parts.tm_year + 1900, parts.tm_mon + 1, parts.tm_mday,
                      parts.tm_hour, parts.tm_min, parts.tm_sec)
    }
}
