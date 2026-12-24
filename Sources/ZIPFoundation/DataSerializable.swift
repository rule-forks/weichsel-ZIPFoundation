//
//  Data+Serialization.swift
//  ZIPFoundation
//
//  Copyright © 2017-2026 Thomas Zoechling, https://www.peakstep.com and the ZIP Foundation project authors.
//  Released under the MIT License.
//
//  See https://github.com/weichsel/ZIPFoundation/blob/main/LICENSE for license information.
//

public import Foundation

#if canImport(Android)
    import Android
#endif

#if os(Android)
    @unsafe public typealias FILEPointer = OpaquePointer
#else
    @unsafe public typealias FILEPointer = UnsafeMutablePointer<FILE>
#endif

protocol DataSerializable {
    static var size: Int { get }
    init?(data: Data, additionalDataProvider: (Int) throws -> Data)
    var data: Data { get }
}

extension Data {
    public enum DataError: Swift.Error {
        case unreadableFile
        case unwritableFile
    }

    mutating func append<T: FixedWidthInteger>(little value: T) {
        Swift.withUnsafeBytes(of: value.littleEndian) { unsafe self.append(contentsOf: $0) }
    }

    func scanValue<T>(start: Int) -> T {
        return unsafe self.withUnsafeBytes {
            unsafe $0.loadUnaligned(fromByteOffset: start, as: T.self)
        }
    }

    static func readStruct<T>(
        from file: FILEPointer,
        at offset: UInt64
    )
        -> T? where T: DataSerializable
    {
        guard offset <= Int64.max else { return nil }
        unsafe fseeko(file, zip_off_t(offset), SEEK_SET)
        guard let data = unsafe try? self.readChunk(of: T.size, from: file) else {
            return nil
        }
        return T(
            data: data,
            additionalDataProvider: { additionalDataSize -> Data in
                return unsafe try self.readChunk(of: additionalDataSize, from: file)
            }
        )
    }

    static func consumePart(
        of size: Int64,
        chunkSize: Int,
        skipCRC32: Bool = false,
        provider: Provider,
        consumer: Consumer
    ) throws -> CRC32 {
        var checksum = CRC32(0)
        guard size > 0 else {
            try consumer(Data())
            return checksum
        }

        let readInOneChunk = (size < chunkSize)
        var chunkSize = readInOneChunk ? Int(size) : chunkSize
        var bytesRead: Int64 = 0
        while bytesRead < size {
            let remainingSize = size - bytesRead
            chunkSize = remainingSize < chunkSize ? Int(remainingSize) : chunkSize
            let data = try provider(bytesRead, chunkSize)
            guard data.isEmpty == false else { throw DataError.unreadableFile }
            try consumer(data)
            if !skipCRC32 {
                checksum = data.crc32(checksum: checksum)
            }
            bytesRead += Int64(chunkSize)
        }
        return checksum
    }

    static func readChunk(of size: Int, from file: FILEPointer) throws -> Data {
        let alignment = MemoryLayout<UInt>.alignment
        #if swift(>=4.1)
            let bytes = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: alignment)
        #else
            let bytes = UnsafeMutableRawPointer.allocate(bytes: size, alignedTo: alignment)
        #endif
        let bytesRead = unsafe fread(bytes, 1, size, file)
        let error = unsafe ferror(file)
        if error > 0 {
            unsafe bytes.deallocate()
            throw DataError.unreadableFile
        }
        #if swift(>=4.1)
            return unsafe Data(bytesNoCopy: bytes, count: bytesRead, deallocator: .custom({ buf, _ in unsafe buf.deallocate() }))
        #else
            let deallocator = Deallocator.custom({ buf, _ in buf.deallocate(bytes: size, alignedTo: 1) })
            return Data(bytesNoCopy: bytes, count: bytesRead, deallocator: deallocator)
        #endif
    }

    static func write(chunk: Data, to file: FILEPointer) throws -> Int {
        var sizeWritten: Int = 0
        unsafe chunk.withUnsafeBytes { rawBufferPointer in
            if let baseAddress = rawBufferPointer.baseAddress, rawBufferPointer.count > 0 {
                let pointer = unsafe baseAddress.assumingMemoryBound(to: UInt8.self)
                sizeWritten = unsafe fwrite(pointer, 1, chunk.count, file)
            }
        }
        let error = unsafe ferror(file)
        if error > 0 {
            throw DataError.unwritableFile
        }
        return sizeWritten
    }

    static func writeLargeChunk(
        _ chunk: Data,
        size: UInt64,
        bufferSize: Int,
        to file: FILEPointer
    ) throws -> UInt64 {
        var sizeWritten: UInt64 = 0
        unsafe chunk.withUnsafeBytes { rawBufferPointer in
            if let baseAddress = rawBufferPointer.baseAddress, rawBufferPointer.count > 0 {
                let pointer = unsafe baseAddress.assumingMemoryBound(to: UInt8.self)

                while sizeWritten < size {
                    let remainingSize = size - sizeWritten
                    let chunkSize = Swift.min(Int(remainingSize), bufferSize)
                    let curPointer = unsafe pointer.advanced(by: Int(sizeWritten))
                    unsafe fwrite(curPointer, 1, chunkSize, file)
                    sizeWritten += UInt64(chunkSize)
                }
            }
        }
        let error = unsafe ferror(file)
        if error > 0 {
            throw DataError.unwritableFile
        }
        return sizeWritten
    }
}
