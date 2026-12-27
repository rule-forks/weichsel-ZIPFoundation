//
//  Shims.swift
//  ZIPFoundation
//
//  Copyright © 2017-2026 Thomas Zoechling, https://www.peakstep.com and the ZIP Foundation project authors.
//  Released under the MIT License.
//
//  See https://github.com/weichsel/ZIPFoundation/blob/main/LICENSE for license information.
//

// The names of POSIX that the archive code uses and Windows lacks, and `zip_off_t`, an offset of 64 bits on every
// platform. Seeking never goes through `off_t` on Windows, which has 32 bits there.

#if os(Windows)

    import Foundation
    import WinSDK

    typealias suseconds_t = Int32

    func timegm(_ time: UnsafeMutablePointer<tm>) -> time_t {
        return unsafe _mkgmtime(time)
    }

    @discardableResult
    func fseeko(_ stream: UnsafeMutablePointer<FILE>, _ offset: Int64, _ whence: Int32) -> Int32 {
        return unsafe _fseeki64(stream, offset, whence)
    }

    func ftello(_ stream: UnsafeMutablePointer<FILE>) -> Int64 {
        return unsafe _ftelli64(stream)
    }

    @discardableResult
    func ftruncate(_ descriptor: Int32, _ length: Int64) -> Int32 {
        return _chsize_s(descriptor, length) == 0 ? 0 : -1
    }

    func fopen(_ path: UnsafePointer<CChar>, _ mode: UnsafePointer<CChar>) -> UnsafeMutablePointer<FILE>? {
        return unsafe _fsopen(path, mode, 0x40)
    }

    func fileno(_ stream: UnsafeMutablePointer<FILE>) -> Int32 {
        return unsafe _fileno(stream)
    }

#endif

#if os(Windows)
    typealias zip_off_t = Int64
#else
    #if canImport(Darwin)
        import Darwin
    #elseif canImport(Glibc)
        import Glibc
    #elseif canImport(Musl)
        import Musl
    #elseif canImport(Android)
        import Android
    #else
        #error("Unsupported platform: ZIPFoundation needs a C library that exposes off_t.")
    #endif
    typealias zip_off_t = off_t
#endif

#if !canImport(ObjectiveC)
    func autoreleasepool<Result>(invoking body: () throws -> Result) rethrows -> Result {
        return try body()
    }
#endif
