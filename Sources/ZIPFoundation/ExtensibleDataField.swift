//
//  Entry+ZIP64.swift
//  ZIPFoundation
//
//  Copyright © 2017-2026 Thomas Zoechling, https://www.peakstep.com and the ZIP Foundation project authors.
//  Released under the MIT License.
//
//  See https://github.com/weichsel/ZIPFoundation/blob/main/LICENSE for license information.
//

public import Foundation

protocol ExtensibleDataField {
    var headerID: UInt16 { get }
    var dataSize: UInt16 { get }
}

struct ExtraField {
    let headerID: UInt16
    let data: Data
}

struct ExtraFields: Swift.Sequence, IteratorProtocol {

    private(set) var remainingData: Data

    init(_ data: Data) {
        self.remainingData = data
    }
}

extension Entry {

    enum EntryError: Swift.Error {
        case missingPermissionsAttributeError
        case missingModificationDateAttributeError
    }

    struct ZIP64ExtendedInformation: ExtensibleDataField {
        let headerID: UInt16 = Archive.ExtraFieldHeaderID.zip64ExtendedInformation.rawValue
        let dataSize: UInt16
        let uncompressedSize: UInt64
        let compressedSize: UInt64
        let relativeOffsetOfLocalHeader: UInt64
        let diskNumberStart: UInt32
    }

    var zip64ExtendedInformation: ZIP64ExtendedInformation? {
        self.centralDirectoryStructure.zip64ExtendedInformation
    }
}

typealias Field = Entry.ZIP64ExtendedInformation.Field

extension Entry.LocalFileHeader {
    var validFields: [Field] {
        var fields: [Field] = []
        if self.uncompressedSize == .max { fields.append(.uncompressedSize) }
        if self.compressedSize == .max { fields.append(.compressedSize) }
        return fields
    }
    var hasZIP64ExtendedInformation: Bool {
        let zip64FieldID = Archive.ExtraFieldHeaderID.zip64ExtendedInformation.rawValue
        return ExtraFields(self.extraFieldData).contains { $0.headerID == zip64FieldID }
    }
}

extension Entry.CentralDirectoryStructure {
    var validFields: [Field] {
        var fields: [Field] = []
        if self.uncompressedSize == .max { fields.append(.uncompressedSize) }
        if self.compressedSize == .max { fields.append(.compressedSize) }
        if self.relativeOffsetOfLocalHeader == .max { fields.append(.relativeOffsetOfLocalHeader) }
        if self.diskNumberStart == .max { fields.append(.diskNumberStart) }
        return fields
    }
    var zip64ExtendedInformation: Entry.ZIP64ExtendedInformation? {
        self.extraFields?.compactMap { $0 as? Entry.ZIP64ExtendedInformation }.first
    }
}

extension Entry.ZIP64ExtendedInformation {

    enum Field {
        case uncompressedSize
        case compressedSize
        case relativeOffsetOfLocalHeader
        case diskNumberStart

        var size: Int {
            switch self {
            case .uncompressedSize, .compressedSize, .relativeOffsetOfLocalHeader:
                return 8

            case .diskNumberStart:
                return 4
            }
        }
    }

    var data: Data {
        var fields: [Field] = []
        if self.uncompressedSize != 0 || self.compressedSize != 0 { fields += [.uncompressedSize, .compressedSize] }
        if self.relativeOffsetOfLocalHeader != 0 { fields.append(.relativeOffsetOfLocalHeader) }
        if self.diskNumberStart != 0 { fields.append(.diskNumberStart) }
        return self.data(
            containing: fields,
            dataSize: self.dataSize,
            relativeOffsetOfLocalHeader: self.relativeOffsetOfLocalHeader
        )
    }

    init?(data: Data, fields: [Field]) {
        let headerSize = ExtraField.headerSize
        guard fields.reduce(0, { $0 + $1.size }) + headerSize == data.count else { return nil }

        var readOffset = headerSize
        func value<T>(of field: Field) -> T where T: BinaryInteger {
            guard fields.contains(field), readOffset + field.size <= data.count else { return 0 }
            defer { readOffset += MemoryLayout<T>.size }
            return data.scanValue(start: readOffset)
        }

        self.dataSize = data.scanValue(start: 2)
        self.uncompressedSize = value(of: .uncompressedSize)
        self.compressedSize = value(of: .compressedSize)
        self.relativeOffsetOfLocalHeader = value(of: .relativeOffsetOfLocalHeader)
        self.diskNumberStart = value(of: .diskNumberStart)
    }

    func data(containing fields: [Field], relativeOffsetOfLocalHeader: UInt64? = nil) -> Data {
        return self.data(
            containing: fields,
            dataSize: UInt16(fields.reduce(0, { $0 + $1.size })),
            relativeOffsetOfLocalHeader: relativeOffsetOfLocalHeader ?? self.relativeOffsetOfLocalHeader
        )
    }

    private func data(containing fields: [Field], dataSize: UInt16, relativeOffsetOfLocalHeader: UInt64) -> Data {
        var data = Data()
        data.append(little: self.headerID)
        data.append(little: dataSize)
        if fields.contains(.uncompressedSize) {
            data.append(little: self.uncompressedSize)
        }
        if fields.contains(.compressedSize) {
            data.append(little: self.compressedSize)
        }
        if fields.contains(.relativeOffsetOfLocalHeader) {
            data.append(little: relativeOffsetOfLocalHeader)
        }
        if fields.contains(.diskNumberStart) {
            data.append(little: self.diskNumberStart)
        }
        return data
    }

    static func extraFieldData(replacingZIP64FieldIn data: Data, with zip64FieldData: Data?) -> Data {
        var updatedData = Data()
        var replacement = zip64FieldData
        var fields = ExtraFields(data)
        while let field = fields.next() {
            if field.headerID != Archive.ExtraFieldHeaderID.zip64ExtendedInformation.rawValue {
                updatedData.append(field.data)
            } else if let zip64FieldData = replacement {
                updatedData.append(zip64FieldData)
                replacement = nil
            }
        }
        updatedData.append(fields.remainingData)
        return updatedData
    }

    static func scanForZIP64Field(in data: Data, fields: [Field]) -> Entry.ZIP64ExtendedInformation? {
        let zip64FieldID = Archive.ExtraFieldHeaderID.zip64ExtendedInformation.rawValue
        guard let zip64Field = ExtraFields(data).first(where: { $0.headerID == zip64FieldID }) else { return nil }
        return Entry.ZIP64ExtendedInformation(data: zip64Field.data, fields: fields)
    }
}

extension ExtraField {
    static let headerSize = 4
}

extension ExtraFields {

    mutating func next() -> ExtraField? {
        guard self.remainingData.count >= ExtraField.headerSize else { return nil }
        let headerID = UInt16(littleEndian: self.remainingData.scanValue(start: 0))
        let dataSize = UInt16(littleEndian: self.remainingData.scanValue(start: 2))
        let fieldSize = ExtraField.headerSize + Int(dataSize)
        guard fieldSize <= self.remainingData.count else { return nil }
        let fieldData = self.remainingData.prefix(fieldSize)
        self.remainingData = self.remainingData.dropFirst(fieldSize)
        return ExtraField(headerID: headerID, data: fieldData)
    }
}
