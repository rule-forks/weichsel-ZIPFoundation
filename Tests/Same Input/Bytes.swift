import Foundation

/// DEFLATE streams written by hand: stored blocks, and a fixed Huffman block with runs.
enum Deflate {
    static func stream(_ data: Data, _ random: inout Random) -> Data {
        random.chance(50) || data.count > 200_000 ? stored(data, &random) : fixed([UInt8](data))
    }

    private static func stored(_ data: Data, _ random: inout Random) -> Data {
        var out = Data()
        var start = data.startIndex
        repeat {
            let count = min(data.endIndex - start, data.count > 100_000 ? 65_535 : random.pick([65_535, 65_535, 1000, 17]))
            let last = start + count == data.endIndex
            out.append(last ? 1 : 0)
            out.le(UInt16(count))
            out.le(~UInt16(count))
            out.append(data[start..<(start + count)])
            start += count
        } while start < data.endIndex
        return out
    }

    private static func fixed(_ bytes: [UInt8]) -> Data {
        var out = Data()
        var (held, count) = (UInt32(0), 0)
        func put(_ value: Int, _ length: Int) {
            held |= UInt32(value) << count
            count += length
            while count >= 8 {
                out.append(UInt8(truncatingIfNeeded: held))
                held >>= 8
                count -= 8
            }
        }
        func code(_ value: Int, _ length: Int) {
            for bit in stride(from: length - 1, through: 0, by: -1) { put((value >> bit) & 1, 1) }
        }
        func literal(_ symbol: Int) {
            switch symbol {
            case 0...143: code(0x30 + symbol, 8)
            case 144...255: code(0x190 + symbol - 144, 9)
            case 256...279: code(symbol - 256, 7)
            default: code(0xC0 + symbol - 280, 8)
            }
        }
        put(1, 1)
        put(1, 2)
        var index = 0
        while index < bytes.count {
            literal(Int(bytes[index]))
            var run = 0
            while index + 1 + run < bytes.count, run < 10, bytes[index + 1 + run] == bytes[index] { run += 1 }
            if run >= 3 {
                literal(257 + run - 3)
                code(0, 5)
                index += run
            }
            index += 1
        }
        literal(256)
        if count > 0 { out.append(UInt8(truncatingIfNeeded: held)) }
        return out
    }
}

/// A ZIP archive written by hand, so both sides read the same bytes: stored and deflated entries, data descriptors,
/// ZIP64 records, comments, and names with and without the flag for UTF-8.
enum Zip {
    static func archive(_ items: [Case.Item], _ random: inout Random) -> Data {
        var out = Data()
        var directory = Data()
        for item in items {
            let utf8 = random.chance(80)
            let name = Data(item.path.utf8)
            var body = item.method == .deflate ? Deflate.stream(item.content, &random) : item.content
            if item.method == .deflate, random.chance(15) { body = Case.damaged(body, &random) }
            let crc = Zip.crc(item.content)
            let descriptor = random.chance(20)
            let zip64 = random.chance(8)
            let system = random.pick([3, 3, 3, 0, 19, 10])
            let mode: Int
            switch item.type {
            case .file: mode = 0o100000
            case .directory: mode = random.chance(90) ? 0o040000 : 0o100000
            case .symlink: mode = 0o120000
            }
            let attributes = system == 0
                ? UInt32(item.type == .directory ? 0x10 : 0x20)
                : UInt32(mode | Int(item.permissions ?? 0o644)) << 16
            let flags = UInt16((utf8 ? 1 << 11 : 0) | (descriptor ? 1 << 3 : 0))
            let time = UInt16(truncatingIfNeeded: random.next())
            let day = UInt16(truncatingIfNeeded: random.next())
            let offset = out.count
            var extra = Data()
            if zip64 {
                extra.le(UInt16(1))
                extra.le(UInt16(16))
                extra.le(UInt64(item.content.count))
                extra.le(UInt64(body.count))
            }
            out.le(UInt32(0x0403_4B50))
            out.le(UInt16(zip64 ? 45 : 20))
            out.le(flags)
            out.le(UInt16(item.method.rawValue))
            out.le(time)
            out.le(day)
            out.le(descriptor ? UInt32(0) : crc)
            out.le(zip64 ? UInt32.max : descriptor ? 0 : UInt32(body.count))
            out.le(zip64 ? UInt32.max : descriptor ? 0 : UInt32(item.content.count))
            out.le(UInt16(name.count))
            out.le(UInt16(extra.count))
            out.append(name)
            out.append(extra)
            out.append(body)
            if descriptor {
                if random.chance(75) { out.le(UInt32(0x0807_4B50)) }
                out.le(crc)
                if zip64 {
                    out.le(UInt64(body.count))
                    out.le(UInt64(item.content.count))
                } else {
                    out.le(UInt32(body.count))
                    out.le(UInt32(item.content.count))
                }
            }
            directory.le(UInt32(0x0201_4B50))
            directory.le(UInt16(system << 8 | 20))
            directory.le(UInt16(zip64 ? 45 : 20))
            directory.le(flags)
            directory.le(UInt16(item.method.rawValue))
            directory.le(time)
            directory.le(day)
            directory.le(crc)
            directory.le(zip64 ? UInt32.max : UInt32(body.count))
            directory.le(zip64 ? UInt32.max : UInt32(item.content.count))
            directory.le(UInt16(name.count))
            directory.le(UInt16(extra.count))
            directory.le(UInt16(0))
            directory.le(UInt16(0))
            directory.le(UInt16(0))
            directory.le(attributes)
            directory.le(UInt32(offset))
            directory.append(name)
            directory.append(extra)
        }
        let start = out.count
        out.append(directory)
        let comment = random.chance(10) ? Data("a comment".utf8) : Data()
        if random.chance(6) {
            let record = out.count
            out.le(UInt32(0x0606_4B50))
            out.le(UInt64(44))
            out.le(UInt16(789))
            out.le(UInt16(45))
            out.le(UInt32(0))
            out.le(UInt32(0))
            out.le(UInt64(items.count))
            out.le(UInt64(items.count))
            out.le(UInt64(directory.count))
            out.le(UInt64(start))
            out.le(UInt32(0x0706_4B50))
            out.le(UInt32(0))
            out.le(UInt64(record))
            out.le(UInt32(1))
        }
        out.le(UInt32(0x0605_4B50))
        out.le(UInt16(0))
        out.le(UInt16(0))
        out.le(UInt16(items.count))
        out.le(UInt16(items.count))
        out.le(UInt32(directory.count))
        out.le(UInt32(start))
        out.le(UInt16(comment.count))
        out.append(comment)
        return out
    }

    private static let table: [UInt32] = (0..<256).map { byte in
        (0..<8).reduce(UInt32(byte)) { value, _ in value & 1 == 1 ? (value >> 1) ^ 0xEDB8_8320 : value >> 1 }
    }

    static func crc(_ data: Data) -> UInt32 {
        ~data.reduce(~0) { table[Int(($0 ^ UInt32($1)) & 0xFF)] ^ ($0 >> 8) }
    }
}

extension Data {
    mutating func le<Number: FixedWidthInteger>(_ number: Number) {
        Swift.withUnsafeBytes(of: number.littleEndian) { append(contentsOf: $0) }
    }
}
