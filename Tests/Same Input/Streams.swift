import Foundation
import ZIPFoundation

struct Stopped: Error {}

enum Streams {
    static let bound = 1 << 24

    static func digest(_ data: Data) -> String {
        "\(data.count) B " + String(data.reduce(0xCBF2_9CE4_8422_2325 as UInt64) { ($0 ^ UInt64($1)) &* 0x100_0000_01B3 }, radix: 16)
    }

    static func provider(_ data: Data) -> Provider {
        { position, size in
            let start = data.startIndex + min(Int(position), data.count)
            return Data(data[start..<min(start + size, data.endIndex)])
        }
    }

    /// A buffer of a few bytes over much data costs a call for every few bytes, in both.
    static func size(_ buffer: Int, for count: Int) -> Int { count > 5000 ? max(buffer, 511) : buffer }

    static func checksum(_ data: Data, _ buffer: Int) -> String {
        var running: UInt32 = 0
        var start = data.startIndex
        let step = size(buffer, for: data.count)
        while start < data.endIndex {
            let end = min(start + step, data.endIndex)
            running = data[start..<end].crc32(checksum: running)
            start = end
        }
        return "\(data.crc32(checksum: 0)) \(running) \(data.crc32(checksum: 0xDEAD_BEEF))"
    }

    static func compressed(_ data: Data, _ buffer: Int) throws -> (stream: Data, crc: UInt32) {
        var stream = Data()
        let crc = try Data.compress(size: Int64(data.count), bufferSize: size(buffer, for: data.count), provider: provider(data)) { stream.append($0) }
        return (stream, crc)
    }

    static func round(_ data: Data, _ buffer: Int) throws -> String {
        let (stream, crc) = try compressed(data, buffer)
        return "\(crc) \(try decompress(stream, buffer, false))"
    }

    static func decompress(_ stream: Data, _ buffer: Int, _ skips: Bool) throws -> String {
        var out = Data()
        var larger = false
        let buffer = size(buffer, for: stream.count)
        do {
            let crc = try Data.decompress(size: Int64(stream.count), bufferSize: buffer, skipCRC32: skips, provider: provider(stream)) { chunk in
                larger = larger || chunk.count > buffer
                out.append(chunk)
                if out.count > bound { throw Stopped() }
            }
            return "\(crc) \(digest(out))\(larger ? " a chunk larger than the buffer" : "")"
        } catch is Stopped {
            return "stopped beyond \(bound) B"
        }
    }
}
