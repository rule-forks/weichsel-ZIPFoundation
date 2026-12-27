//
//  Archive+MemoryFile.swift
//  ZIPFoundation
//
//  Copyright © 2017-2026 Thomas Zoechling, https://www.peakstep.com and the ZIP Foundation project authors.
//  Released under the MIT License.
//
//  See https://github.com/weichsel/ZIPFoundation/blob/main/LICENSE for license information.
//

#if os(macOS) || os(iOS) || os(tvOS) || os(visionOS) || os(watchOS) || os(Linux)
    public import Foundation
#else
    import Foundation
#endif

extension Archive {
    var isMemoryArchive: Bool { return self.url.scheme == memoryURLScheme }
}

#if swift(>=5.0) && (os(macOS) || os(iOS) || os(tvOS) || os(visionOS) || os(watchOS) || os(Linux))

    extension Archive {

        class MemoryFile {

            private(set) var data: Data
            private var offset = 0

            init(data: Data = Data()) {
                self.data = data
            }

            func open(mode: AccessMode) throws -> FILEPointer {
                let cookie = unsafe Unmanaged.passRetained(self)
                #if os(macOS) || os(iOS) || os(tvOS) || os(visionOS) || os(watchOS)
                    guard
                        let result = unsafe mode.isWritable
                            ? funopen(cookie.toOpaque(), readStub, writeStub, seekStub, closeStub)
                            : funopen(cookie.toOpaque(), readStub, nil, seekStub, closeStub)
                    else { throw MemoryFileError.invalidMemoryFile }
                #else
                    let stubs = unsafe cookie_io_functions_t(read: readStub, write: writeStub, seek: seekStub, close: closeStub)
                    guard let result = unsafe fopencookie(cookie.toOpaque(), mode.posixMode, stubs)
                    else { throw MemoryFileError.invalidMemoryFile }
                #endif
                return unsafe result
            }
        }

        public var data: Data? { return self.memoryFile?.data }
    }

    public enum MemoryFileError: Swift.Error {
        case invalidMemoryFile
    }

    extension Archive.MemoryFile {

        fileprivate func readData(buffer: UnsafeMutableRawBufferPointer) -> Int {
            guard offset >= 0, offset < data.count else { return 0 }
            let size = min(buffer.count, data.count - offset)
            let start = data.startIndex
            unsafe self.data.copyBytes(to: buffer.bindMemory(to: UInt8.self), from: start + offset..<start + offset + size)
            self.offset += size
            return size
        }

        fileprivate func writeData(buffer: UnsafeRawBufferPointer) -> Int {
            let start = self.data.startIndex
            if self.offset < self.data.count && self.offset + buffer.count > self.data.count {
                self.data.removeSubrange(start + self.offset..<start + self.data.count)
            } else if offset > data.count {
                self.data.append(Data(count: self.offset - self.data.count))
            }
            if self.offset == self.data.count {
                unsafe self.data.append(buffer.bindMemory(to: UInt8.self))
            } else {
                let start = self.data.startIndex
                unsafe self.data.replaceSubrange(
                    start + self.offset..<start + self.offset + buffer.count,
                    with: buffer.bindMemory(to: UInt8.self)
                )
            }
            self.offset += buffer.count
            return buffer.count
        }

        fileprivate func seek(offset: Int, whence: Int32) -> Int {
            var result = -1
            if whence == SEEK_SET {
                result = offset
            } else if whence == SEEK_CUR {
                result = self.offset + offset
            } else if whence == SEEK_END {
                result = data.count + offset
            }
            self.offset = result
            return self.offset
        }
    }

    private func fileFromCookie(cookie: UnsafeRawPointer) -> Archive.MemoryFile {
        return unsafe Unmanaged<Archive.MemoryFile>.fromOpaque(cookie).takeUnretainedValue()
    }

    private func closeStub(_ cookie: UnsafeMutableRawPointer?) -> Int32 {
        if let cookie = unsafe cookie {
            unsafe Unmanaged<Archive.MemoryFile>.fromOpaque(cookie).release()
        }
        return 0
    }

    #if os(macOS) || os(iOS) || os(tvOS) || os(visionOS) || os(watchOS)

        private func readStub(
            _ cookie: UnsafeMutableRawPointer?,
            _ bytePtr: UnsafeMutablePointer<Int8>?,
            _ count: Int32
        ) -> Int32 {
            guard let cookie = unsafe cookie, let bytePtr = unsafe bytePtr else { return 0 }
            return unsafe Int32(
                fileFromCookie(cookie: cookie).readData(
                    buffer: UnsafeMutableRawBufferPointer(start: bytePtr, count: Int(count))
                )
            )
        }

        private func writeStub(
            _ cookie: UnsafeMutableRawPointer?,
            _ bytePtr: UnsafePointer<Int8>?,
            _ count: Int32
        ) -> Int32 {
            guard let cookie = unsafe cookie, let bytePtr = unsafe bytePtr else { return 0 }
            return unsafe Int32(
                fileFromCookie(cookie: cookie).writeData(
                    buffer: UnsafeRawBufferPointer(start: bytePtr, count: Int(count))
                )
            )
        }

        private func seekStub(
            _ cookie: UnsafeMutableRawPointer?,
            _ offset: fpos_t,
            _ whence: Int32
        ) -> fpos_t {
            guard let cookie = unsafe cookie else { return 0 }
            return unsafe fpos_t(fileFromCookie(cookie: cookie).seek(offset: Int(offset), whence: whence))
        }

    #else

        extension Archive.AccessMode {

            var posixMode: String {
                switch self {
                case .read: return "rb"
                case .create: return "wb+"
                case .update: return "rb+"
                }
            }
        }

        private func readStub(
            _ cookie: UnsafeMutableRawPointer?,
            _ bytePtr: UnsafeMutablePointer<Int8>?,
            _ count: Int
        ) -> Int {
            guard let cookie = unsafe cookie, let bytePtr = unsafe bytePtr else { return 0 }
            return unsafe fileFromCookie(cookie: cookie).readData(
                buffer: UnsafeMutableRawBufferPointer(start: bytePtr, count: count)
            )
        }

        private func writeStub(
            _ cookie: UnsafeMutableRawPointer?,
            _ bytePtr: UnsafePointer<Int8>?,
            _ count: Int
        ) -> Int {
            guard let cookie = unsafe cookie, let bytePtr = unsafe bytePtr else { return 0 }
            return unsafe fileFromCookie(cookie: cookie).writeData(
                buffer: UnsafeRawBufferPointer(start: bytePtr, count: count)
            )
        }

        private func seekStub(
            _ cookie: UnsafeMutableRawPointer?,
            _ offset: UnsafeMutablePointer<Int>?,
            _ whence: Int32
        ) -> Int32 {
            guard let cookie = unsafe cookie, let offset = unsafe offset else { return 0 }
            let result = unsafe fileFromCookie(cookie: cookie).seek(offset: Int(offset.pointee), whence: whence)
            guard result >= 0 else { return -1 }
            unsafe offset.pointee = result
            return 0
        }
    #endif
#endif
