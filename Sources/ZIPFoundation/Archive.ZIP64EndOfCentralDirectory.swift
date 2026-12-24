//
//  Archive+ZIP64.swift
//  ZIPFoundation
//
//  Copyright © 2017-2026 Thomas Zoechling, https://www.peakstep.com and the ZIP Foundation project authors.
//  Released under the MIT License.
//
//  See https://github.com/weichsel/ZIPFoundation/blob/main/LICENSE for license information.
//

public import Foundation

let zip64EOCDRecordStructSignature = 0x0606_4b50
let zip64EOCDLocatorStructSignature = 0x0706_4b50

extension Archive {
    struct ZIP64EndOfCentralDirectory {
        let record: ZIP64EndOfCentralDirectoryRecord
        let locator: ZIP64EndOfCentralDirectoryLocator
    }

    struct ZIP64EndOfCentralDirectoryRecord: DataSerializable {
        let zip64EOCDRecordSignature = UInt32(zip64EOCDRecordStructSignature)
        let sizeOfZIP64EndOfCentralDirectoryRecord: UInt64
        let versionMadeBy: UInt16
        let versionNeededToExtract: UInt16
        let numberOfDisk: UInt32
        let numberOfDiskStart: UInt32
        let totalNumberOfEntriesOnDisk: UInt64
        let totalNumberOfEntriesInCentralDirectory: UInt64
        let sizeOfCentralDirectory: UInt64
        let offsetToStartOfCentralDirectory: UInt64
        let zip64ExtensibleDataSector: Data
    }

    struct ZIP64EndOfCentralDirectoryLocator: DataSerializable {
        let zip64EOCDLocatorSignature = UInt32(zip64EOCDLocatorStructSignature)
        let numberOfDiskWithZIP64EOCDRecordStart: UInt32
        let relativeOffsetOfZIP64EOCDRecord: UInt64
        let totalNumberOfDisk: UInt32
    }
}

extension Archive.ZIP64EndOfCentralDirectoryRecord {
    var data: Data {
        var data = Data()
        data.append(little: self.zip64EOCDRecordSignature)
        data.append(little: self.sizeOfZIP64EndOfCentralDirectoryRecord)
        data.append(little: self.versionMadeBy)
        data.append(little: self.versionNeededToExtract)
        data.append(little: self.numberOfDisk)
        data.append(little: self.numberOfDiskStart)
        data.append(little: self.totalNumberOfEntriesOnDisk)
        data.append(little: self.totalNumberOfEntriesInCentralDirectory)
        data.append(little: self.sizeOfCentralDirectory)
        data.append(little: self.offsetToStartOfCentralDirectory)
        data.append(self.zip64ExtensibleDataSector)
        return data
    }

    init?(data: Data, additionalDataProvider provider: (Int) throws -> Data) {
        guard data.count == Archive.ZIP64EndOfCentralDirectoryRecord.size else { return nil }
        guard data.scanValue(start: 0) == zip64EOCDRecordSignature else { return nil }
        self.sizeOfZIP64EndOfCentralDirectoryRecord = data.scanValue(start: 4)
        self.versionMadeBy = data.scanValue(start: 12)
        self.versionNeededToExtract = data.scanValue(start: 14)
        self.numberOfDisk = data.scanValue(start: 16)
        self.numberOfDiskStart = data.scanValue(start: 20)
        self.totalNumberOfEntriesOnDisk = data.scanValue(start: 24)
        self.totalNumberOfEntriesInCentralDirectory = data.scanValue(start: 32)
        self.sizeOfCentralDirectory = data.scanValue(start: 40)
        self.offsetToStartOfCentralDirectory = data.scanValue(start: 48)
        self.zip64ExtensibleDataSector = Data()
    }

    init(
        record: Archive.ZIP64EndOfCentralDirectoryRecord,
        numberOfEntriesOnDisk: UInt64,
        numberOfEntriesInCD: UInt64,
        sizeOfCentralDirectory: UInt64,
        offsetToStartOfCD: UInt64
    ) {
        self.sizeOfZIP64EndOfCentralDirectoryRecord = record.sizeOfZIP64EndOfCentralDirectoryRecord
        self.versionMadeBy = record.versionMadeBy
        self.versionNeededToExtract = record.versionNeededToExtract
        self.numberOfDisk = record.numberOfDisk
        self.numberOfDiskStart = record.numberOfDiskStart
        self.totalNumberOfEntriesOnDisk = numberOfEntriesOnDisk
        self.totalNumberOfEntriesInCentralDirectory = numberOfEntriesInCD
        self.sizeOfCentralDirectory = sizeOfCentralDirectory
        self.offsetToStartOfCentralDirectory = offsetToStartOfCD
        self.zip64ExtensibleDataSector = record.zip64ExtensibleDataSector
    }
}

extension Archive.ZIP64EndOfCentralDirectoryLocator {
    var data: Data {
        var data = Data()
        data.append(little: self.zip64EOCDLocatorSignature)
        data.append(little: self.numberOfDiskWithZIP64EOCDRecordStart)
        data.append(little: self.relativeOffsetOfZIP64EOCDRecord)
        data.append(little: self.totalNumberOfDisk)
        return data
    }

    init?(data: Data, additionalDataProvider provider: (Int) throws -> Data) {
        guard data.count == Archive.ZIP64EndOfCentralDirectoryLocator.size else { return nil }
        guard data.scanValue(start: 0) == zip64EOCDLocatorSignature else { return nil }
        self.numberOfDiskWithZIP64EOCDRecordStart = data.scanValue(start: 4)
        self.relativeOffsetOfZIP64EOCDRecord = data.scanValue(start: 8)
        self.totalNumberOfDisk = data.scanValue(start: 16)
    }

    init(locator: Archive.ZIP64EndOfCentralDirectoryLocator, offsetOfZIP64EOCDRecord: UInt64) {
        self.numberOfDiskWithZIP64EOCDRecordStart = locator.numberOfDiskWithZIP64EOCDRecordStart
        self.relativeOffsetOfZIP64EOCDRecord = offsetOfZIP64EOCDRecord
        self.totalNumberOfDisk = locator.totalNumberOfDisk
    }
}

extension Archive.ZIP64EndOfCentralDirectory {
    var data: Data { record.data + locator.data }
}

nonisolated(unsafe) var maxUInt32 = UInt32.max
nonisolated(unsafe) var maxUInt16 = UInt16.max

var maxCompressedSize: UInt32 { unsafe maxUInt32 }
var maxUncompressedSize: UInt32 { unsafe maxUInt32 }
var maxOffsetOfLocalFileHeader: UInt32 { unsafe maxUInt32 }
var maxOffsetOfCentralDirectory: UInt32 { unsafe maxUInt32 }
var maxSizeOfCentralDirectory: UInt32 { unsafe maxUInt32 }
var maxTotalNumberOfEntries: UInt16 { unsafe maxUInt16 }

extension Archive.ZIP64EndOfCentralDirectoryRecord {
    static let size = 56
}

extension Archive.ZIP64EndOfCentralDirectoryLocator {
    static let size = 20
}
