import Foundation
import Testing
import ZIPFoundation

@Suite
struct `ZIPFoundation Fork Tests` {}

extension `ZIPFoundation Fork Tests` {
    private struct Refused: Error {}

    private static func text(count: Int) -> Data {
        Data((0..<count).map { UInt8(truncatingIfNeeded: $0 / 7 &* 31 ^ $0 / 1000) })
    }

    private static func provider(_ data: Data) -> Provider {
        { position, size in
            let start = min(Int(position), data.count)
            return Data(data[start..<min(start + size, data.count)])
        }
    }

    @Test
    func `a checksum goes on from the value of the bytes before`() {
        let digits = Data("123456789".utf8)

        #expect(digits.crc32(checksum: 0) == 0xCBF4_3926)
        for split in 0...digits.count {
            let first = digits.prefix(split).crc32(checksum: 0)
            #expect(digits.dropFirst(split).crc32(checksum: first) == 0xCBF4_3926)
        }
    }

    @Test(arguments: [0, 1, 1023, 1024, 1025, 4096, 100_000], [1, 100, 1024, 1 << 18])
    func `what is compressed is decompressed in chunks no larger than the buffer`(count: Int, bufferSize: Int) throws {
        let data = Self.text(count: count)
        var compressed = Data()
        var chunks: [Int] = []
        let written = try Data.compress(
            size: Int64(data.count),
            bufferSize: bufferSize,
            provider: Self.provider(data)
        ) { chunk in
            chunks.append(chunk.count)
            compressed.append(chunk)
        }
        var decompressed = Data()
        let read = try Data.decompress(
            size: Int64(compressed.count),
            bufferSize: bufferSize,
            skipCRC32: false,
            provider: Self.provider(compressed)
        ) { chunk in
            chunks.append(chunk.count)
            decompressed.append(chunk)
        }

        #expect(decompressed == data)
        #expect(written == data.crc32(checksum: 0))
        #expect(read == written)
        #expect(chunks.allSatisfy { $0 <= bufferSize })
    }

    @Test
    func `a consumer that refuses stops a stream that expands without end`() throws {
        let size = 1 << 24
        var compressed = Data()
        _ = try Data.compress(size: Int64(size), bufferSize: 1 << 16, provider: { Data(count: $1) }) {
            compressed.append($0)
        }
        var taken = 0
        #expect(throws: Refused.self) {
            _ = try Data.decompress(
                size: Int64(compressed.count),
                bufferSize: 1 << 10,
                skipCRC32: true,
                provider: Self.provider(compressed)
            ) { chunk in
                taken += chunk.count
                if taken > 4096 { throw Refused() }
            }
        }
        #expect(taken <= 4096 + (1 << 10))
    }

    @Test
    func `a stream that is cut off is an error`() throws {
        let data = Self.text(count: 10_000)
        var compressed = Data()
        _ = try Data.compress(size: Int64(data.count), bufferSize: 512, provider: Self.provider(data)) {
            compressed.append($0)
        }
        let half = Data(compressed.prefix(compressed.count / 2))

        #expect(throws: (any Error).self) {
            _ = try Data.decompress(
                size: Int64(half.count),
                bufferSize: 512,
                skipCRC32: false,
                provider: Self.provider(half),
                consumer: { _ in }
            )
        }
    }

    @Test
    func `the whole buffers filled before a fault are given, as the original gives them`() {
        // A stored block of 200 bytes, then a block of the reserved type.
        let stream = Data([0x00, 200, 0, 55, 0xFF]) + Self.text(count: 200) + Data([0x07])
        var taken = Data()

        #expect(throws: (any Error).self) {
            _ = try Data.decompress(
                size: Int64(stream.count),
                bufferSize: 64,
                skipCRC32: false,
                provider: { _, _ in stream }
            ) { taken.append($0) }
        }
        #expect(taken == Self.text(count: 192))
    }

    @Test
    func `an archive in memory keeps the kind, permissions and date of its entries`() throws {
        let archive = try Archive(accessMode: .create)
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let data = Self.text(count: 5000)
        let entries: [(path: String, type: Entry.EntryType, permissions: UInt16)] = [
            ("file", .file, 0o600), ("folder/", .directory, 0o700), ("link", .symlink, 0o777),
        ]
        for entry in entries {
            let content = entry.type == .symlink ? Data("file".utf8) : data
            try archive.addEntry(
                with: entry.path,
                type: entry.type,
                uncompressedSize: entry.type == .directory ? 0 : Int64(content.count),
                modificationDate: date,
                permissions: entry.permissions,
                compressionMethod: .deflate,
                provider: Self.provider(content)
            )
        }
        let copy = try Archive(data: try #require(archive.data), accessMode: .read)

        #expect(copy.map(\.path) == entries.map(\.path))
        for entry in entries {
            let read = try #require(copy[entry.path])
            #expect(read.type == entry.type)
            #expect((read.fileAttributes[.posixPermissions] as? NSNumber)?.uint16Value == entry.permissions)
            #expect(read.fileAttributes[.modificationDate] as? Date == date)
        }
        #expect(try #require(copy["file"]).compressedSize < 5000)
    }
}
