import Foundation

/// Reads a DEFLATE stream only to take one fault that RFC 1951 names out of it. No other bit changes, and the walk
/// ends where the stream is broken in another way.
struct Mending {
    enum Fault {
        /// The second length of a stored block becomes the complement of the first (3.2.4).
        case storedLengths
        /// The stream ends before a block whose code lengths form no Huffman code (3.2.2 and 3.2.7).
        case codeLengths
    }

    private let fault: Fault
    private var bytes: [UInt8]
    private var bit = 0

    static func stream(_ data: Data, _ fault: Fault) -> Data {
        var walk = Mending(fault: fault, bytes: [UInt8](data))
        while walk.block() == true {}
        return Data(walk.bytes)
    }

    /// The deflated body behind each local header, up to the next record of the archive.
    static func archive(_ data: Data, _ fault: Fault) -> Data {
        var bytes = [UInt8](data)
        let records = bytes.indices.dropLast(3).filter { index in
            bytes[index] == 0x50 && bytes[index + 1] == 0x4B && [[1, 2], [3, 4], [5, 6], [6, 6], [7, 8]].contains([bytes[index + 2], bytes[index + 3]])
        }
        for (place, start) in records.enumerated() where bytes[start + 2] == 3 && start + 30 <= bytes.count {
            func number(_ offset: Int) -> Int { Int(bytes[start + offset]) | Int(bytes[start + offset + 1]) << 8 }
            let body = start + 30 + number(26) + number(28)
            let end = records.dropFirst(place + 1).first { $0 >= body } ?? bytes.count
            guard number(8) == 8, body < end else { continue }
            bytes.replaceSubrange(body..<end, with: stream(Data(bytes[body..<end]), fault))
        }
        return Data(bytes)
    }

    private mutating func take(_ count: Int) -> Int? {
        guard bit + count <= bytes.count * 8 else { return nil }
        var value = 0
        for place in 0..<count { value |= Int(bytes[(bit + place) / 8] >> UInt8((bit + place) % 8) & 1) << place }
        bit += count
        return value
    }

    /// Whether another block follows; nil where the stream is broken.
    private mutating func block() -> Bool? {
        let start = bit
        guard let last = take(1), let kind = take(2) else { return nil }
        switch kind {
        case 0:
            bit = (bit + 7) / 8 * 8
            guard let count = take(16), take(16) != nil else { return nil }
            if fault == .storedLengths {
                bytes[bit / 8 - 2] = UInt8(~count & 0xFF)
                bytes[bit / 8 - 1] = UInt8(~count >> 8 & 0xFF)
            }
            bit += count * 8
        case 1:
            let lengths = [(8, 144), (9, 112), (7, 24), (8, 8)].flatMap { Array(repeating: $0.0, count: $0.1) }
            guard symbols(Codes(lengths), Codes(Array(repeating: 5, count: 30))) else { return nil }
        case 2:
            guard let codes = codes() else { return nil }
            guard let (literals, distances) = codes.formed else {
                if fault == .codeLengths { end(at: start) }
                return nil
            }
            guard symbols(literals, distances) else { return nil }
        default: return nil
        }
        return last == 0
    }

    /// A last block of the fixed code that holds only its end: 1, 01 and seven zeros.
    private mutating func end(at start: Int) {
        for place in 0..<10 {
            let mask = UInt8(1 << ((start + place) % 8))
            if place < 2 { bytes[(start + place) / 8] |= mask } else { bytes[(start + place) / 8] &= ~mask }
        }
    }

    private struct Read { let formed: (Codes, Codes)? }

    private struct Codes {
        var symbols: [Int: Int] = [:]
        /// Whether each run of bits is the start of one symbol: no code too many, and none without a symbol.
        let isWhole: Bool
        let isUnused: Bool
        /// The one code with an unused half that the format allows.
        let isOneBit: Bool

        init(_ lengths: [Int]) {
            let used = lengths.filter { $0 > 0 }
            isWhole = used.reduce(0) { $0 + 1 << (15 - $1) } == 1 << 15
            isUnused = used.isEmpty
            isOneBit = used == [1]
            var code = 0
            for length in 1...15 {
                for symbol in lengths.indices where lengths[symbol] == length {
                    symbols[1 << length | code] = symbol
                    code += 1
                }
                code <<= 1
            }
        }
    }

    private mutating func symbol(_ codes: Codes) -> Int? {
        var code = 1
        for _ in 1...15 {
            guard let next = take(1) else { return nil }
            code = code << 1 | next
            if let symbol = codes.symbols[code] { return symbol }
        }
        return nil
    }

    /// The codes of a dynamic block, `formed` as nil where its lengths form none; nil where the stream ends in them.
    private mutating func codes() -> Read? {
        guard let literals = take(5), let distances = take(5), let count = take(4) else { return nil }
        var runs = [Int](repeating: 0, count: 19)
        for place in [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15].prefix(count + 4) {
            guard let length = take(3) else { return nil }
            runs[place] = length
        }
        let book = Codes(runs)
        guard literals <= 286 - 257, book.isWhole else { return Read(formed: nil) }
        var lengths: [Int] = []
        while lengths.count < literals + distances + 258 {
            guard let read = symbol(book) else { return nil }
            switch read {
            case 16:
                guard let last = lengths.last else { return Read(formed: nil) }
                guard let more = take(2) else { return nil }
                lengths += Array(repeating: last, count: more + 3)
            case 17, 18:
                guard let more = take(read == 17 ? 3 : 7) else { return nil }
                lengths += Array(repeating: 0, count: more + (read == 17 ? 3 : 11))
            default: lengths.append(read)
            }
        }
        guard lengths.count == literals + distances + 258, lengths[256] > 0 else { return Read(formed: nil) }
        let literal = Codes(Array(lengths.prefix(literals + 257)))
        let distance = Codes(Array(lengths.dropFirst(literals + 257)))
        guard literal.isWhole || literal.isOneBit, distance.isWhole || distance.isOneBit || distance.isUnused else { return Read(formed: nil) }
        return Read(formed: (literal, distance))
    }

    private mutating func symbols(_ literals: Codes, _ distances: Codes) -> Bool {
        while let read = symbol(literals) {
            if read < 256 { continue }
            if read == 256 { return true }
            let extra = read < 265 || read == 285 ? 0 : (read - 261) / 4
            guard read < 286, take(extra) != nil, let distance = symbol(distances), distance < 30,
                take(distance < 4 ? 0 : distance / 2 - 1) != nil
            else { return false }
        }
        return false
    }
}
