import Foundation
import ZIPFoundation

/// A folder of one call, removed after it. No text an operation gives names it.
struct Folder {
    let url: URL

    init() throws {
        url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("same-zip-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    func remove() {
        let paths = (FileManager.default.enumerator(atPath: url.path)?.allObjects as? [String]) ?? []
        for path in paths.sorted() {
            let place = url.appendingPathComponent(path).path
            if (try? FileManager.default.attributesOfItem(atPath: place))?[.type] as? FileAttributeType != .typeSymbolicLink {
                try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: place)
            }
        }
        try? FileManager.default.removeItem(at: url)
    }

    static func described(_ error: any Error) -> String {
        if let error = error as? Archive.ArchiveError { return "\(error)" }
        let error = error as NSError
        return "\(error.domain) \(error.code)"
    }

    /// A time of an entry that names no date is the time of reading, which differs from run to run.
    static func time(_ date: Date?) -> String {
        guard let date else { return "-" }
        return abs(date.timeIntervalSinceNow) < 86_400 ? "now" : "\(date.timeIntervalSince1970)"
    }

    /// All below `root`: kind, permissions, time of a file, and what it holds or points at.
    static func tree(_ root: URL, omitting: (String) -> Bool = { _ in false }) -> String {
        let manager = FileManager.default
        let paths = ((manager.enumerator(atPath: root.path)?.allObjects as? [String]) ?? []).sorted()
        return paths.map { path in
            let place = root.appendingPathComponent(path).path
            guard let attributes = try? manager.attributesOfItem(atPath: place) else { return "\(path) unreadable" }
            let kind = attributes[.type] as? FileAttributeType
            let permissions = (attributes[.posixPermissions] as? NSNumber)?.intValue ?? -1
            let time = Folder.time(attributes[.modificationDate] as? Date)
            switch kind {
            case .typeSymbolicLink?:
                return "\(path) -> \((try? manager.destinationOfSymbolicLink(atPath: place)) ?? "?")"
            case .typeDirectory?:
                return "\(path)/ \(String(permissions, radix: 8))"
            default:
                if omitting(path) { return "\(path) left behind" }
                let held = manager.contents(atPath: place).map(Streams.digest) ?? "unreadable"
                return "\(path) \(String(permissions, radix: 8)) \(time) \(held)"
            }
        }.joined(separator: "\n")
    }
}

enum Reading {
    static func described(_ archive: Archive, _ buffer: Int, _ skips: Bool, leftovers: Bool = true) -> String {
        var lines: [String] = []
        var count = 0
        for entry in archive {
            count += 1
            if count > 40 { break }
            let attributes = entry.fileAttributes
            let permissions = (attributes[.posixPermissions] as? NSNumber)?.intValue ?? -1
            let time = Folder.time(attributes[.modificationDate] as? Date)
            var line = "\(entry.path.debugDescription) \(entry.type) \(String(permissions, radix: 8)) \(time) "
                + "crc \(entry.checksum) of \(entry.uncompressedSize)\(entry.isCompressed ? " compressed" : " stored \(entry.compressedSize)") "
                + "found \(archive[entry.path] == entry)"
            if !entry.isCompressed || entry.type == .file { line += " units \(archive.totalUnitCountForReading(entry))" }
            var out = Data()
            let progress = Progress(totalUnitCount: 0)
            let size = Streams.size(buffer, for: Int(clamping: entry.uncompressedSize))
            do {
                let crc = try archive.extract(entry, bufferSize: size, skipCRC32: skips, progress: progress) {
                    out.append($0)
                    if out.count > Streams.bound { throw Stopped() }
                }
                line += " gives \(crc) \(Streams.digest(out)) progress \(progress.completedUnitCount)/\(progress.totalUnitCount)"
            } catch is Stopped {
                line += " stopped"
            } catch {
                line += " refused \(Folder.described(error)) after \(!leftovers ? "-" : out.count > 0 ? "some" : "none")"
            }
            lines.append(line)
        }
        return lines.joined(separator: "\n")
    }

    static func memory(_ input: Case) throws -> String {
        do {
            let archive = try Archive(data: input.archive, accessMode: .read)
            return described(archive, input.buffer, input.skips, leftovers: input.leftovers)
        } catch {
            throw Refusal(given: [], error: Said(error))
        }
    }

    static func disk(_ input: Case) throws -> String {
        let folder = try Folder()
        defer { folder.remove() }
        let file = folder.url.appendingPathComponent("archive.zip")
        try input.archive.write(to: file)
        do {
            let archive = try Archive(url: file, accessMode: .read, pathEncoding: input.skips ? .utf8 : nil)
            var lines = [described(archive, input.buffer, input.skips, leftovers: input.leftovers)]
            var index = 0
            var refused: Set<String> = []
            for entry in archive {
                index += 1
                if index > 10 || entry.uncompressedSize > Streams.bound { break }
                let place = folder.url.appendingPathComponent("out/\(index)")
                do {
                    let crc = try archive.extract(entry, to: place, bufferSize: Streams.size(input.buffer, for: Int(clamping: entry.uncompressedSize)), skipCRC32: input.skips)
                    lines.append("\(index) written \(crc)")
                } catch {
                    lines.append("\(index) refused \(Folder.described(error))")
                    refused.insert("\(index)")
                }
            }
            lines.append(Folder.tree(folder.url.appendingPathComponent("out")) { !input.leftovers && refused.contains($0) })
            return lines.joined(separator: "\n")
        } catch {
            throw Refusal(given: [], error: Said(error))
        }
    }

    static func unzipped(_ input: Case) throws -> String {
        let folder = try Folder()
        defer { folder.remove() }
        let file = folder.url.appendingPathComponent("archive.zip")
        let out = folder.url.appendingPathComponent("out")
        try input.archive.write(to: file)
        if let archive = try? Archive(url: file, accessMode: .read), archive.contains(where: { $0.uncompressedSize > Streams.bound }) { return "too large to unzip" }
        let progress = Progress(totalUnitCount: 0)
        var said = "unzipped"
        do {
            try FileManager.default.unzipItem(at: file, to: out, skipCRC32: input.skips, progress: progress)
        } catch {
            said = "refused \(Folder.described(error))"
        }
        let omits = !input.leftovers && said != "unzipped"
        return "\(said) progress \(omits ? "-" : "\(progress.completedUnitCount)")/\(progress.totalUnitCount)\n\(Folder.tree(out) { _ in omits })"
    }
}

/// An error as text that is the same in every process.
struct Said: Error, CustomStringConvertible {
    let description: String

    init(_ error: any Error) { description = Folder.described(error) }
}
