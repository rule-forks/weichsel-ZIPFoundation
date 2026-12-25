//
//  Data+Compression.swift
//  ZIPFoundation
//
//  Copyright © 2017-2026 Thomas Zoechling, https://www.peakstep.com and the ZIP Foundation project authors.
//  Released under the MIT License.
//
//  See https://github.com/weichsel/ZIPFoundation/blob/main/LICENSE for license information.
//

import Byte
import CRC
public import Foundation
import IETF_RFC_1951

public enum CompressionMethod: UInt16 {
    case none = 0
    case deflate = 8
}

public typealias CRC32 = UInt32
public typealias Consumer = (_ data: Data) throws -> Void
public typealias Provider = (_ position: Int64, _ size: Int) throws -> Data

extension Data {
    public func crc32(checksum: CRC32) -> CRC32 {
        var crc = CRC<UInt32>(.v42, resuming: checksum)
        unsafe self.withUnsafeBytes { unsafe crc.update($0) }
        return crc.value
    }

    public static func compress(size: Int64, bufferSize: Int, provider: Provider, consumer: Consumer) throws -> CRC32 {
        return try self.encode(size: size, bufferSize: bufferSize, provider: provider, consumer: consumer)
    }

    public static func decompress(
        size: Int64,
        bufferSize: Int,
        skipCRC32: Bool,
        provider: Provider,
        consumer: Consumer
    ) throws -> CRC32 {
        #if os(macOS) || os(iOS) || os(tvOS) || os(visionOS) || os(watchOS)
            return try self.decode(
                size: size,
                bufferSize: bufferSize,
                skipCRC32: skipCRC32,
                provider: provider,
                consumer: consumer
            )
        #else
            return try self.decode(bufferSize: bufferSize, skipCRC32: skipCRC32, provider: provider, consumer: consumer)
        #endif
    }
}

extension Data {
    private static let decompressionStep = 256

    static func encode(size: Int64, bufferSize: Int, provider: Provider, consumer: Consumer) throws -> CRC32 {
        guard bufferSize > 0 else { throw CompressionError.corruptedData }
        var compressor = IETF.RFC.`1951`.Compressor()
        var checksum = CRC<UInt32>(.v42)
        var output = [Byte]()
        var position: Int64 = 0
        while true {
            let readSize = Int(Swift.min(size - position, Int64(bufferSize)))
            let input = try provider(position, readSize)
            unsafe input.withUnsafeBytes { bytes in
                unsafe checksum.update(bytes)
                unsafe compressor.update(bytes.bindMemory(to: Byte.self), into: &output)
            }
            guard input.isEmpty == false, position + Int64(bufferSize) < size else { break }
            try self.deliver(&output, bufferSize: bufferSize, isFlushed: true, to: consumer)
            position += Int64(readSize)
        }
        compressor.finish(into: &output)
        try self.deliver(&output, bufferSize: bufferSize, isFlushed: true, to: consumer)
        return checksum.value
    }

    static func decode(
        size: Int64 = .max,
        bufferSize: Int,
        skipCRC32: Bool,
        provider: Provider,
        consumer: Consumer
    ) throws -> CRC32 {
        guard bufferSize > 0 else { throw CompressionError.corruptedData }
        var decompressor = IETF.RFC.`1951`.Decompressor()
        var checksum = CRC<UInt32>(.v42)
        var output = [Byte]()
        var position: Int64 = 0
        func process(_ data: Data) throws {
            try consumer(data)
            if skipCRC32 == false { unsafe data.withUnsafeBytes { unsafe checksum.update($0) } }
        }
        repeat {
            let chunk = try provider(position, Int(Swift.min(size - position, Int64(bufferSize))))
            position += Int64(chunk.count)
            guard chunk.isEmpty == false else { throw CompressionError.corruptedData }
            try unsafe chunk.withUnsafeBytes { bytes in
                var input = unsafe bytes.bindMemory(to: Byte.self)[...]
                while unsafe input.isEmpty == false, decompressor.isFinished == false {
                    do {
                        let step = unsafe UnsafeBufferPointer(rebasing: input.prefix(self.decompressionStep))
                        try unsafe decompressor.update(step, into: &output)
                    } catch {
                        try self.deliver(&output, bufferSize: bufferSize, isFlushed: false, to: process)
                        throw CompressionError.corruptedData
                    }
                    unsafe input = unsafe input.dropFirst(self.decompressionStep)
                    try self.deliver(&output, bufferSize: bufferSize, isFlushed: false, to: process)
                }
            }
            try self.deliver(&output, bufferSize: bufferSize, isFlushed: true, to: process)
        } while decompressor.isFinished == false
        return checksum.value
    }

    private static func deliver(
        _ output: inout [Byte],
        bufferSize: Int,
        isFlushed: Bool,
        to consumer: Consumer
    ) throws {
        var given = 0
        while output.count - given >= bufferSize {
            try consumer(output[given..<given + bufferSize].withUnsafeBytes { unsafe Data($0) })
            given += bufferSize
        }
        if isFlushed { try consumer(output[given...].withUnsafeBytes { unsafe Data($0) }) }
        output.removeFirst(isFlushed ? output.count : given)
    }

    func builtInCRC32(checksum: CRC32) -> CRC32 { self.crc32(checksum: checksum) }
}
