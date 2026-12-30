import Foundation

/// A file or folder on the phone.
struct PhoneItem: Equatable {
    var handle: UInt32
    var name: String
    var isFolder: Bool
    var size: UInt64
    var modified: Date?
}

struct PhoneStorage: Equatable {
    let id: UInt32
    let name: String
    let total: UInt64
    let free: UInt64
}

/// Speaks MTP with the phone, one question at a time.
public final class MTPDevice {
    /// What the phone calls the top of a storage.
    static let top: UInt32 = 0xFFFF_FFFF

    private enum Code {
        static let info: UInt16 = 0x1001, open: UInt16 = 0x1002, close: UInt16 = 0x1003
        static let storages: UInt16 = 0x1004, storageInfo: UInt16 = 0x1005
        static let handles: UInt16 = 0x1007, itemInfo: UInt16 = 0x1008
        static let delete: UInt16 = 0x100B, sendInfo: UInt16 = 0x100C, send: UInt16 = 0x100D
        static let move: UInt16 = 0x1019, part: UInt16 = 0x101B, largePart: UInt16 = 0x95C1
        static let property: UInt16 = 0x9803, setProperty: UInt16 = 0x9804, properties: UInt16 = 0x9805
    }
    private enum Property {
        static let format: UInt32 = 0xDC02, size: UInt32 = 0xDC04, name: UInt32 = 0xDC07, modified: UInt32 = 0xDC09
    }
    private enum Answer {
        static let ok: UInt16 = 0x2001, noItem: UInt16 = 0x2009, full: UInt16 = 0x200C, isOpen: UInt16 = 0x201E
    }
    private static let folder: UInt16 = 0x3001
    private static let undefined: UInt16 = 0x3000
    private static let transfer = 1 << 20

    private let link: MTPLink
    private let lock = NSLock()
    private var number: UInt32 = 0
    private var isLost = false
    private var abilities: Set<UInt16> = []
    /// Called once, on whichever thread noticed it.
    var onLost: (() -> Void)?

    public init(_ link: MTPLink) { self.link = link }

    /// Starts a session, and first ends the one a program left behind that stopped halfway.
    public func open() throws {
        do {
            try call(Code.open, [1])
        } catch PhoneError.refused(Answer.isOpen) {
            try call(Code.close)
            number = 0
            try call(Code.open, [1])
        }
        var reader = MTPReader(try call(Code.info).data, at: 8)
        _ = try reader.text()
        _ = try reader.number(UInt16.self)
        abilities = Set(try reader.list(UInt16.self))
    }

    public func close() {
        _ = try? call(Code.close)
        link.close()
    }

    /// Empty while the phone is locked or only charges.
    func storages() throws -> [PhoneStorage] {
        var reader = MTPReader(try call(Code.storages).data)
        return try reader.list(UInt32.self).compactMap { id in
            var info = MTPReader(try call(Code.storageInfo, [id]).data, at: 6)
            let total = try info.number(UInt64.self), free = try info.number(UInt64.self)
            _ = try info.number(UInt32.self)
            let name = try info.text()
            return total > 0 ? PhoneStorage(id: id, name: name, total: total, free: free) : nil
        }
    }

    // MARK: - Reading

    func children(of folder: UInt32, in storage: UInt32) throws -> [PhoneItem] {
        // The top is short, and phones differ in how they list its properties.
        if folder != Self.top, abilities.contains(Code.properties), let items = try? listed(folder) { return items }
        if isLost { throw PhoneError.lost }
        var reader = MTPReader(try call(Code.handles, [storage, 0, folder]).data)
        return try reader.list(UInt32.self).compactMap { handle in
            do { return try item(handle) } catch PhoneError.refused { return nil }
        }
    }

    /// The whole folder in four questions, instead of one per file.
    private func listed(_ folder: UInt32) throws -> [PhoneItem] {
        var items: [UInt32: PhoneItem] = [:], order: [UInt32] = []
        for property in [Property.name, Property.format, Property.size, Property.modified] {
            var reader = MTPReader(try call(Code.properties, [folder, 0, property, 0, 1]).data)
            for _ in 0..<(try reader.number(UInt32.self)) {
                let handle = try reader.number(UInt32.self)
                _ = try reader.number(UInt16.self)
                guard let value = try reader.value(type: try reader.number()) else { throw PhoneError.notSupported }
                // Some phones list the folder itself too.
                guard handle != folder else { continue }
                switch (property, value) {
                case (Property.name, .text(let name)):
                    items[handle] = PhoneItem(handle: handle, name: name, isFolder: false, size: 0)
                    order.append(handle)
                case (Property.format, .number(let format)): items[handle]?.isFolder = format == UInt64(Self.folder)
                case (Property.size, .number(let size)): items[handle]?.size = size
                case (Property.modified, .text(let text)): items[handle]?.modified = MTPDate.date(text)
                default: break
                }
            }
        }
        return order.compactMap { items[$0] }.filter { !$0.name.isEmpty }
    }

    private func item(_ handle: UInt32) throws -> PhoneItem {
        let data = try call(Code.itemInfo, [handle]).data
        var reader = MTPReader(data, at: 4)
        let format = try reader.number(UInt16.self)
        reader = MTPReader(data, at: 8)
        var size = UInt64(try reader.number(UInt32.self))
        reader = MTPReader(data, at: 52)
        let name = try reader.text()
        _ = try reader.text()
        let modified = MTPDate.date(try reader.text())
        // 4 GB and more doesn't fit there.
        if size == 0xFFFF_FFFF, let exact = try? call(Code.property, [handle, Property.size]).data {
            var reader = MTPReader(exact)
            size = try reader.number()
        }
        return PhoneItem(handle: handle, name: name, isFolder: format == Self.folder, size: size, modified: modified)
    }

    func read(_ handle: UInt32, from offset: UInt64, count: Int) throws -> Data {
        if abilities.contains(Code.largePart) {
            return try call(Code.largePart, [handle, UInt32(truncatingIfNeeded: offset), UInt32(offset >> 32), UInt32(count)]).data
        }
        guard abilities.contains(Code.part), offset + UInt64(count) <= UInt64(UInt32.max) else { throw PhoneError.notSupported }
        return try call(Code.part, [handle, UInt32(offset), UInt32(count)]).data
    }

    // MARK: - Changing

    /// Returns the new file's handle.
    func send(_ file: FileHandle, size: UInt64, named name: String, to folder: UInt32, in storage: UInt32) throws -> UInt32 {
        let handle = try announce(name, format: Self.undefined, size: size, to: folder, in: storage)
        try call(Code.send, sending: (size, { try file.read(upToCount: $0) ?? Data() }))
        return handle
    }

    func makeFolder(_ name: String, in folder: UInt32, storage: UInt32) throws -> UInt32 {
        try announce(name, format: Self.folder, size: 0, to: folder, in: storage)
    }

    private func announce(_ name: String, format: UInt16, size: UInt64, to folder: UInt32, in storage: UInt32) throws -> UInt32 {
        var info = Data()
        info.add(storage)
        info.add(format)
        info.add(UInt16(0))
        info.add(UInt32(clamping: size))
        // Thumbnail and picture sizes, which only pictures from a camera have.
        info.append(Data(count: 26))
        info.add(folder == Self.top ? 0 : folder)
        info.add(UInt16(format == Self.folder ? 1 : 0))
        info.append(Data(count: 8))
        info.add(text: name)
        info.add(text: "")
        info.add(text: MTPDate.text(Date()))
        info.add(text: "")
        let answer = try call(Code.sendInfo, [storage, folder], sending: Self.source(info))
        guard answer.values.count >= 3 else { throw PhoneError.notSupported }
        return answer.values[2]
    }

    func delete(_ handle: UInt32) throws {
        // These two mean everything on the phone.
        guard handle != 0, handle != Self.top else { throw PhoneError.notSupported }
        try call(Code.delete, [handle])
    }

    func rename(_ handle: UInt32, to name: String) throws {
        var text = Data()
        text.add(text: name)
        try call(Code.setProperty, [handle, Property.name], sending: Self.source(text))
    }

    func move(_ handle: UInt32, to folder: UInt32, in storage: UInt32) throws {
        guard abilities.contains(Code.move) else { throw PhoneError.notSupported }
        try call(Code.move, [handle, storage, folder == Self.top ? 0 : folder])
    }

    // MARK: - Messages

    private typealias Source = (size: UInt64, next: (Int) throws -> Data)

    private static func source(_ data: Data) -> Source {
        var rest = data
        return (UInt64(data.count), { count in
            defer { rest = Data(rest.dropFirst(count)) }
            return Data(rest.prefix(count))
        })
    }

    @discardableResult
    private func call(_ code: UInt16, _ parameters: [UInt32] = [], sending source: Source? = nil) throws -> (data: Data, values: [UInt32]) {
        lock.lock()
        defer { lock.unlock() }
        guard !isLost else { throw PhoneError.lost }
        let id = number
        number &+= 1
        let answer: (code: UInt16, data: Data, values: [UInt32])
        do {
            var question = Self.header(size: UInt64(parameters.count * 4), kind: 1, code: code, id: id)
            parameters.forEach { question.add($0) }
            try link.send(question, timeout: 10)
            if let source { try send(source, code: code, id: id) }
            answer = try receive()
        } catch {
            // What the phone says next could belong to this question, so the session is over.
            isLost = true
            onLost?()
            throw PhoneError.lost
        }
        switch answer.code {
        case Answer.ok: return (answer.data, answer.values)
        case Answer.noItem: throw PhoneError.notFound
        case Answer.full: throw PhoneError.full
        default: throw PhoneError.refused(answer.code)
        }
    }

    private static func header(size: UInt64, kind: UInt16, code: UInt16, id: UInt32) -> Data {
        var data = Data()
        data.add(UInt32(clamping: size + 12))
        data.add(kind)
        data.add(code)
        data.add(id)
        return data
    }

    private func send(_ source: Source, code: UInt16, id: UInt32) throws {
        var packet = Self.header(size: source.size, kind: 2, code: code, id: id)
        var left = source.size
        repeat {
            // Each part goes from memory before the next: a file can have gigabytes.
            try autoreleasepool {
                while left > 0, packet.count < Self.transfer {
                    let part = try source.next(Int(min(left, UInt64(Self.transfer - packet.count))))
                    guard !part.isEmpty else { throw PhoneError.lost }
                    packet.append(part)
                    left -= UInt64(part.count)
                }
                try link.send(packet, timeout: 60)
                // A transfer ends with a packet that isn't full, if need be an empty one.
                if left == 0, packet.count % link.packetSize == 0 { try link.send(Data(), timeout: 10) }
                packet = Data()
            }
        } while left > 0
    }

    /// The phone's data, if it has any, and its answer. It may take a while to list a large folder
    /// or to store a file.
    private func receive() throws -> (code: UInt16, data: Data, values: [UInt32]) {
        var data = Data()
        var packet = try next()
        var (size, kind, code) = try Self.head(packet)
        if kind == 2 {
            data = Data(packet.dropFirst(12))
            while data.count < size - 12 { data.append(try link.receive(timeout: 30)) }
            packet = try next()
            (size, kind, code) = try Self.head(packet)
        }
        guard kind == 3 else { throw PhoneError.lost }
        var reader = MTPReader(packet, at: 12), values: [UInt32] = []
        for _ in 0..<((packet.count - 12) / 4) { values.append(try reader.number()) }
        return (code, data, values)
    }

    private func next() throws -> Data {
        while true {
            let packet = try link.receive(timeout: 90)
            if !packet.isEmpty { return packet }
        }
    }

    private static func head(_ packet: Data) throws -> (size: Int, kind: UInt16, code: UInt16) {
        guard packet.count >= 12 else { throw PhoneError.lost }
        var reader = MTPReader(packet)
        return (Int(try reader.number(UInt32.self)), try reader.number(), try reader.number())
    }
}
