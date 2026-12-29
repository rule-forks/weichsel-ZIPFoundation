//
//  Date+ZIP.swift
//  ZIPFoundation
//
//  Copyright © 2017-2026 Thomas Zoechling, https://www.peakstep.com and the ZIP Foundation project authors.
//  Released under the MIT License.
//
//  See https://github.com/weichsel/ZIPFoundation/blob/main/LICENSE for license information.
//

import Foundation

#if canImport(Android)
    import Android
#endif

extension Date {

    private var universalTimeFields: (year: Int32, month: Int32, day: Int32, hour: Int32, minute: Int32, second: Int32)? {
        var time = time_t(self.timeIntervalSince1970)
        #if os(Windows)
            var fields = tm()
            guard unsafe gmtime_s(&fields, &time) == 0 else { return nil }
            return (fields.tm_year, fields.tm_mon, fields.tm_mday, fields.tm_hour, fields.tm_min, fields.tm_sec)
        #else
            guard let pointer = unsafe gmtime(&time) else { return nil }
            let fields = unsafe pointer.pointee
            return unsafe (
                fields.tm_year, fields.tm_mon, fields.tm_mday, fields.tm_hour, fields.tm_min, fields.tm_sec
            )
        #endif
    }

    var fileModificationDateTime: (UInt16, UInt16) {
        return (self.fileModificationDate, self.fileModificationTime)
    }

    var fileModificationDate: UInt16 {
        guard let unixTime = self.universalTimeFields else {
            return 0
        }
        var year = unixTime.year + 1900
        year = year >= 1980 ? year : 1980
        year = year <= 2099 ? year : 2099
        let month = unixTime.month + 1
        let day = unixTime.day
        return (UInt16)(day + ((month) * 32) + ((year - 1980) * 512))
    }

    var fileModificationTime: UInt16 {
        guard let unixTime = self.universalTimeFields else {
            return 0
        }
        let hour = unixTime.hour
        let minute = unixTime.minute
        let second = unixTime.second
        return (UInt16)((second / 2) + (minute * 32) + (hour * 2048))
    }

    init(dateTime: (UInt16, UInt16)) {
        var msdosDateTime = Int(dateTime.0)
        msdosDateTime <<= 16
        msdosDateTime |= Int(dateTime.1)
        let second = Int32((msdosDateTime & 31) * 2)
        let minute = Int32((msdosDateTime >> 5) & 63)
        let hour = Int32((Int(dateTime.1) >> 11) & 31)
        let day = Int32((msdosDateTime >> 16) & 31)
        let month = Int32((msdosDateTime >> 21) & 15) - 1
        let year = Int32(1980 + (msdosDateTime >> 25)) - 1900
        #if os(Windows)
            var unixTime = tm()
            unixTime.tm_sec = second
            unixTime.tm_min = minute
            unixTime.tm_hour = hour
            unixTime.tm_mday = day
            unixTime.tm_mon = month
            unixTime.tm_year = year
        #else
            var unixTime = unsafe tm()
            unsafe unixTime.tm_sec = second
            unsafe unixTime.tm_min = minute
            unsafe unixTime.tm_hour = hour
            unsafe unixTime.tm_mday = day
            unsafe unixTime.tm_mon = month
            unsafe unixTime.tm_year = year
        #endif
        let time = unsafe timegm(&unixTime)
        self = Date(timeIntervalSince1970: TimeInterval(time))
    }

    #if os(macOS) || os(iOS) || os(tvOS) || os(visionOS) || os(watchOS) || os(Linux) || os(Android)
        init(timespec: timespec) {
            let seconds = 1.0e-9 * Double(timespec.tv_nsec)
            let timeIntervalSince1970 = TimeInterval(timespec.tv_sec)
            let absoluteTimeIntervalSince1970 = Constants.absoluteTimeIntervalSince1970
            self.init(timeIntervalSinceReferenceDate: (timeIntervalSince1970 - absoluteTimeIntervalSince1970) + seconds)
        }
    #endif
}

extension Date {

    fileprivate enum Constants {
        #if os(macOS) || os(iOS) || os(tvOS) || os(visionOS) || os(watchOS)
            static let absoluteTimeIntervalSince1970 = kCFAbsoluteTimeIntervalSince1970
        #else
            static let absoluteTimeIntervalSince1970: Double = 978307200.0
        #endif
    }
}

#if os(macOS) || os(iOS) || os(tvOS) || os(visionOS) || os(watchOS) || os(Linux) || os(Android)
    extension stat {

        var lastAccessDate: Date {
            #if os(macOS) || os(iOS) || os(tvOS) || os(visionOS) || os(watchOS)
                return Date(timespec: st_atimespec)
            #else
                return Date(timespec: st_atim)
            #endif
        }
    }

    extension timeval {

        init(timeIntervalSince1970: TimeInterval) {
            let (integral, fractional) = modf(timeIntervalSince1970)
            self.init(tv_sec: time_t(integral), tv_usec: suseconds_t(1.0e6 * fractional))
        }
    }
#endif
