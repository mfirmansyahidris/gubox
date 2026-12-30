import Foundation
@testable import GuBoxPhone

/// Answers MTP the way an Android phone does, with its files in memory.
final class FakePhone: MTPLink {
    struct Entry {
        var name: String
        var parent: UInt32
        var data: Data?
        var storage: UInt32
    }

    let packetSize = 512
    var entries: [UInt32: Entry] = [:]
    var storages: [UInt32: String] = [0x10001: "Internal storage"]
    var free: UInt64 = 1 << 30
    var isOpen = false
    var isUnplugged = false
    /// Unplugs itself when it is asked for a part of a file once more than this.
    var unplugsAfterReads = Int.max
    /// Refuses these operations.
    var refused: Set<UInt16> = []
    var hasPropertyLists = true
    private(set) var asked: [UInt16] = []
    private(set) var emptyPackets = 0
    private var next: UInt32 = 1
    private var replies: [Data] = []
    private var waiting: (code: UInt16, id: UInt32, values: [UInt32])?
    private var incoming = Data()
    private var announced: UInt32?

    @discardableResult
    func add(_ name: String, _ data: Data?, in parent: UInt32 = 0, storage: UInt32 = 0x10001) -> UInt32 {
        defer { next += 1 }
        entries[next] = Entry(name: name, parent: parent, data: data, storage: storage)
        return next
    }

    func names(in parent: UInt32 = 0) -> [String] { entries.values.filter { $0.parent == parent }.map(\.name).sorted() }

    func close() {}

    func receive(timeout: TimeInterval) throws -> Data {
        guard !isUnplugged, !replies.isEmpty else { throw PhoneError.lost }
        return replies.removeFirst()
    }

    func send(_ data: Data, timeout: TimeInterval) throws {
        guard !isUnplugged else { throw PhoneError.lost }
        if waiting != nil {
            if data.isEmpty { emptyPackets += 1 }
            incoming.append(data)
            var reader = MTPReader(incoming)
            let size = Int(try reader.number(UInt32.self))
            // A full last packet needs an empty one behind it.
            guard incoming.count == size, size % packetSize != 0 || data.isEmpty, let question = waiting else { return }
            waiting = nil
            finish(question.code, question.id, question.values, Data(incoming.dropFirst(12)))
            return
        }
        var reader = MTPReader(data, at: 6)
        let code = try reader.number(UInt16.self), id = try reader.number(UInt32.self)
        let values = try (0..<((data.count - 12) / 4)).map { _ in try reader.number(UInt32.self) }
        asked.append(code)
        if [0x100C, 0x100D, 0x9804].contains(code) {
            waiting = (code, id, values)
            incoming = Data()
        } else {
            finish(code, id, values, nil)
        }
    }

    private func answer(_ code: UInt16, _ id: UInt32, _ values: [UInt32] = []) {
        var data = Data()
        data.add(UInt32(12 + values.count * 4)); data.add(UInt16(3)); data.add(code); data.add(id)
        values.forEach { data.add($0) }
        replies.append(data)
    }

    private func give(_ body: Data, _ code: UInt16, _ id: UInt32) {
        var data = Data()
        data.add(UInt32(12 + body.count)); data.add(UInt16(2)); data.add(code); data.add(id)
        data.append(body)
        var rest = data[...]
        while !rest.isEmpty { replies.append(Data(rest.prefix(1000))); rest = rest.dropFirst(1000) }
        if data.count % packetSize == 0 { replies.append(Data()) }
        answer(0x2001, id)
    }

    private func finish(_ code: UInt16, _ id: UInt32, _ values: [UInt32], _ sent: Data?) {
        if refused.contains(code) { return answer(0x200F, id) }
        if code == 0x95C1 {
            unplugsAfterReads -= 1
            if unplugsAfterReads < 0 { isUnplugged = true }
        }
        var body = Data()
        func top(_ handle: UInt32) -> UInt32 { handle == .max ? 0 : handle }
        switch code {
        case 0x1002:
            answer(isOpen ? 0x201E : 0x2001, id)
            isOpen = true
        case 0x1003:
            isOpen = false
            answer(0x2001, id)
        case 0x1001:
            body.append(Data(count: 8)); body.add(text: "android.com: 1.0;"); body.add(UInt16(0))
            let abilities: [UInt16] = [0x1019, 0x101B, 0x95C1] + (hasPropertyLists ? [0x9805] : [])
            body.add(UInt32(abilities.count)); abilities.forEach { body.add($0) }
            give(body, code, id)
        case 0x1004:
            body.add(UInt32(storages.count)); storages.keys.sorted().forEach { body.add($0) }
            give(body, code, id)
        case 0x1005:
            body.append(Data(count: 6)); body.add(UInt64(2 << 30)); body.add(free); body.add(UInt32(0))
            body.add(text: storages[values[0]] ?? ""); body.add(text: "")
            give(body, code, id)
        case 0x1007:
            let found = entries.filter { $0.value.parent == top(values[2]) && $0.value.storage == values[0] }.keys.sorted()
            body.add(UInt32(found.count)); found.forEach { body.add($0) }
            give(body, code, id)
        case 0x1008:
            guard let entry = entries[values[0]] else { return answer(0x2009, id) }
            body.add(entry.storage); body.add(UInt16(entry.data == nil ? 0x3001 : 0x3000)); body.add(UInt16(0))
            body.add(UInt32(entry.data?.count ?? 0)); body.append(Data(count: 40))
            body.add(text: entry.name); body.add(text: ""); body.add(text: "20261230T101500"); body.add(text: "")
            give(body, code, id)
        case 0x9805:
            let found = [values[0]] + entries.filter { $0.value.parent == values[0] }.keys.sorted()
            body.add(UInt32(found.count))
            for handle in found {
                guard let entry = entries[handle] else { return answer(0x2009, id) }
                body.add(handle); body.add(UInt16(values[2]))
                switch values[2] {
                case 0xDC07: body.add(UInt16(0xFFFF)); body.add(text: entry.name)
                case 0xDC02: body.add(UInt16(4)); body.add(UInt16(entry.data == nil ? 0x3001 : 0x3000))
                case 0xDC04: body.add(UInt16(8)); body.add(UInt64(entry.data?.count ?? 0))
                default: body.add(UInt16(0xFFFF)); body.add(text: "20261230T101500")
                }
            }
            give(body, code, id)
        case 0x95C1:
            guard let data = entries[values[0]]?.data else { return answer(0x2009, id) }
            let start = Int(values[1]) | Int(values[2]) << 32
            give(Data(data.dropFirst(start).prefix(Int(values[3]))), code, id)
        case 0x100B:
            guard entries.removeValue(forKey: values[0]) != nil else { return answer(0x2009, id) }
            answer(0x2001, id)
        case 0x100C:
            var reader = MTPReader(sent!, at: 4)
            let format = try! reader.number(UInt16.self)
            reader = MTPReader(sent!, at: 52)
            let name = try! reader.text()
            if entries.values.contains(where: { $0.name == name && $0.parent == top(values[1]) }) { return answer(0x2002, id) }
            let handle = add(name, format == 0x3001 ? nil : Data(), in: top(values[1]), storage: values[0])
            announced = handle
            answer(0x2001, id, [values[0], values[1], handle])
        case 0x100D:
            entries[announced!]?.data = sent
            answer(0x2001, id)
        case 0x9804:
            var reader = MTPReader(sent!)
            entries[values[0]]?.name = try! reader.text()
            answer(0x2001, id)
        case 0x1019:
            entries[values[0]]?.parent = values[2]
            entries[values[0]]?.storage = values[1]
            answer(0x2001, id)
        default: answer(0x2005, id)
        }
    }
}
