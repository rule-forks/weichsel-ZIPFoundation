import Foundation
import ZIPFoundation

/// Everything one numbered input holds. All of it comes from the seeded generator, and no library makes any of it.
struct Case {
    let bytes: Data
    var stream: Data
    let buffer: Int
    let skips: Bool
    var archive: Data
    let steps: [Step]
    let inMemory: Bool
    /// Whether what a refused extraction left is compared: the size and bytes of the file, and the progress it reported.
    var leftovers = true

    func mended(_ fault: Mending.Fault) -> Case {
        var input = self
        input.stream = Mending.stream(stream, fault)
        input.archive = Mending.archive(archive, fault)
        return input
    }

    struct Item {
        let path: String
        let type: Entry.EntryType
        let content: Data
        let method: CompressionMethod
        let permissions: UInt16?
        let date: Date
    }

    enum Step {
        case add(Item, cancelled: Bool)
        case remove(Int, cancelled: Bool)
        case replace(Int, Item)
    }

    var shown: String {
        let steps = steps.map { step in
            switch step {
            case .add(let item, let cancelled): return "add \(Self.shown(item))\(cancelled ? " cancelled" : "")"
            case .remove(let index, let cancelled): return "remove \(index)\(cancelled ? " cancelled" : "")"
            case .replace(let index, let item): return "replace \(index) with \(Self.shown(item))"
            }
        }
        return "bytes \(bytes.count), stream \(stream.prefix(64).base64EncodedString()) of \(stream.count), buffer \(buffer), skips \(skips), "
            + "archive \(archive.prefix(600).base64EncodedString()) of \(archive.count), \(inMemory ? "memory" : "disk"), \(steps)"
    }

    private static func shown(_ item: Item) -> String {
        "\(item.path.debugDescription) \(item.type) \(item.content.count) B \(item.method) \(item.permissions.map { String($0, radix: 8) } ?? "-") \(item.date.timeIntervalSince1970)"
    }

    init(_ random: inout Random) {
        bytes = Self.content(&random)
        buffer = random.pick([1, 2, 7, 64, 511, 1024, 4096, 16_384, 65_536, 262_144])
        skips = random.chance(30)
        var stream = Deflate.stream(random.chance(70) ? bytes : Self.content(&random), &random)
        if random.chance(40) { stream = Self.damaged(stream, &random) }
        if random.chance(4) { stream = Self.noise(random.number(0...300), &random) }
        self.stream = stream
        var items: [Item] = []
        for _ in 0..<random.pick([0, 1, 1, 2, 3, 5]) { items.append(Self.item(&random)) }
        var archive = Zip.archive(items, &random)
        if random.chance(35) { archive = Self.damaged(archive, &random) }
        self.archive = archive
        inMemory = random.chance(50)
        var steps: [Step] = []
        for _ in 0..<random.number(1...6) {
            switch random.number(0...9) {
            case 0...5: steps.append(.add(Self.item(&random), cancelled: random.chance(6)))
            case 6, 7: steps.append(.remove(random.number(0...7), cancelled: random.chance(10)))
            default: steps.append(.replace(random.number(0...7), Self.item(&random)))
            }
        }
        self.steps = steps
    }

    static func item(_ random: inout Random) -> Item {
        let type: Entry.EntryType = random.pick([.file, .file, .file, .file, .directory, .symlink])
        var path = random.pick(["a", "b.txt", "dir/c", "dir/sub/d", "é", "日本.txt", "two words", "x-y_z", "a", "dir/a"])
        if random.chance(8) { path = random.pick(["", ".", "..", "../up", "/root", "dir/../a", "a\\b", "c:d", "a/", "dir//e", String(repeating: "n", count: 300)]) }
        var content = content(&random)
        if type == .directory {
            content = Data()
            if !path.hasSuffix("/") { path += "/" }
        }
        if type == .symlink {
            content = Data(random.pick(["a", "b.txt", "dir/c", "../out", "/etc", "missing", ".", "dir/sub", ""]).utf8)
        }
        let date = random.chance(5)
            ? random.pick([0, 315_532_799, 315_532_800, 4_354_819_199, 2_147_483_648] as [Double])
            : Double(random.number(315_600_000...4_000_000_000)) + Double(random.pick([0, 0, 1])) / 2
        return Item(
            path: path, type: type, content: content,
            method: random.chance(55) ? .deflate : .none,
            permissions: random.chance(50) ? nil : random.pick([0o644, 0o755, 0o600, 0o777, 0o400, 0o000, 0o4755, 0o1777] as [UInt16]),
            date: Date(timeIntervalSince1970: date)
        )
    }

    /// Mostly small, sometimes up to a few MB; repeating, text-like or random.
    static func content(_ random: inout Random) -> Data {
        let size: Int
        switch random.number(0...999) {
        case 0...99: size = 0
        case 100...649: size = random.number(1...64)
        case 650...929: size = random.number(65...4096)
        case 930...996: size = random.number(4097...70_000)
        case 997, 998: size = random.number(70_001...400_000)
        default: size = random.number(1_000_000...5_000_000)
        }
        switch random.number(0...3) {
        case 0: return Data(repeating: UInt8(random.number(0...255)), count: size)
        case 1: return noise(size, &random)
        default:
            let words = ["zip ", "entry ", "the ", "a", "\n", "é", "0000", "archive/"].map { Array($0.utf8) }
            var bytes: [UInt8] = []
            bytes.reserveCapacity(size + 8)
            while bytes.count < size { bytes += random.pick(words) }
            return Data(bytes.prefix(size))
        }
    }

    static func noise(_ count: Int, _ random: inout Random) -> Data {
        var bytes = [UInt8](repeating: 0, count: count)
        var value: UInt64 = 0
        for index in 0..<count {
            if index % 8 == 0 { value = random.next() }
            bytes[index] = UInt8(truncatingIfNeeded: value >> UInt64((index % 8) * 8))
        }
        return Data(bytes)
    }

    static func damaged(_ data: Data, _ random: inout Random) -> Data {
        var bytes = [UInt8](data)
        for _ in 0..<random.pick([1, 1, 2, 4]) {
            guard !bytes.isEmpty else { break }
            let place = random.number(0...(bytes.count - 1))
            switch random.number(0...5) {
            case 0: bytes[place] ^= UInt8(1 << random.number(0...7))
            case 1: bytes[place] = random.pick([0, 1, 0x7F, 0x80, 0xFF] as [UInt8])
            case 2: bytes.removeSubrange(place...)
            case 3: bytes.removeSubrange(place..<min(bytes.count, place + random.number(1...30)))
            case 4: bytes.insert(contentsOf: noise(random.number(1...30), &random), at: place)
            default:
                let back = max(0, bytes.count - random.number(1...60))
                if back < bytes.count { bytes[back] = UInt8(random.number(0...255)) }
            }
        }
        return Data(bytes)
    }
}
