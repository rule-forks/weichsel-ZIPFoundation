import Foundation
import ZIPFoundation

enum Changing {
    static func add(_ item: Case.Item, to archive: Archive, _ buffer: Int, _ progress: Progress) throws {
        try archive.addEntry(
            with: item.path, type: item.type, uncompressedSize: item.type == .directory ? 0 : Int64(item.content.count),
            modificationDate: item.date, permissions: item.permissions, compressionMethod: item.method,
            bufferSize: Streams.size(buffer, for: item.content.count), progress: progress, provider: Streams.provider(item.content)
        )
    }

    /// The entry a step names, counted round the entries the archive holds.
    static func entry(_ index: Int, of archive: Archive) -> Entry? {
        let entries = Array(archive)
        return entries.isEmpty ? nil : entries[index % entries.count]
    }

    /// The steps of the input on one archive. `each` sees what each step said.
    static func changed(_ input: Case, _ archive: Archive, _ each: (String) -> Void) {
        for step in input.steps {
            let progress = Progress(totalUnitCount: 0)
            var said: String
            do {
                switch step {
                case .add(let item, let cancelled):
                    if cancelled { progress.cancel() }
                    try add(item, to: archive, input.buffer, progress)
                    said = "added"
                case .remove(let index, let cancelled):
                    if cancelled { progress.cancel() }
                    if let entry = entry(index, of: archive) {
                        said = "removing"
                        try archive.remove(entry, bufferSize: max(input.buffer, 511), progress: progress)
                    } else {
                        said = "nothing to remove"
                    }
                case .replace(let index, let item):
                    if let entry = entry(index, of: archive) { try archive.remove(entry) }
                    try add(item, to: archive, input.buffer, progress)
                    said = "replaced"
                }
            } catch {
                said = "refused \(Folder.described(error))"
            }
            // The count of a removal is of compressed bytes, which may differ between the two.
            if case .remove = step {
                said += progress.completedUnitCount == progress.totalUnitCount ? " progress full" : " progress \(progress.completedUnitCount == 0 ? "none" : "part")"
            } else {
                said += " progress \(progress.completedUnitCount)/\(progress.totalUnitCount)"
            }
            each(said)
        }
    }

    static func plan(_ input: Case) throws -> String {
        let folder = try Folder()
        defer { folder.remove() }
        let file = folder.url.appendingPathComponent("archive.zip")
        do {
            let archive = input.inMemory ? try Archive(accessMode: .create) : try Archive(url: file, accessMode: .create)
            var lines: [String] = []
            changed(input, archive) { lines.append("\($0)\n\(Reading.described(archive, input.buffer, false))") }
            let data = input.inMemory ? archive.data ?? Data() : try Data(contentsOf: file)
            // With every entry stored, both write the same archive, byte for byte.
            if archive.allSatisfy({ !$0.isCompressed }) { lines.append("archive \(Streams.digest(data))") }
            let copy = input.inMemory ? try Archive(data: data, accessMode: .update) : try Archive(url: file, accessMode: .update)
            lines.append("reopened\n\(Reading.described(copy, input.buffer, input.skips))")
            return lines.joined(separator: "\n")
        } catch {
            throw Refusal(given: [], error: Said(error))
        }
    }

    static func tree(_ input: Case) throws -> String {
        let folder = try Folder()
        defer { folder.remove() }
        let manager = FileManager.default
        let source = folder.url.appendingPathComponent("source")
        let archive = folder.url.appendingPathComponent("tree.zip")
        let out = folder.url.appendingPathComponent("out")
        try manager.createDirectory(at: source, withIntermediateDirectories: true)
        var method = CompressionMethod.none
        var made: [(URL, Case.Item)] = []
        for step in input.steps {
            guard case .add(let item, _) = step, !item.path.isEmpty, !item.path.hasPrefix("/"), !item.path.contains(".."), item.path.utf8.count < 200 else { continue }
            method = item.method
            let place = source.appendingPathComponent(item.path)
            guard (try? manager.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true)) != nil else { continue }
            switch item.type {
            case .directory: try? manager.createDirectory(at: place, withIntermediateDirectories: true)
            case .file: if manager.createFile(atPath: place.path, contents: item.content) { made.append((place, item)) }
            case .symlink: try? manager.createSymbolicLink(atPath: place.path, withDestinationPath: String(decoding: item.content, as: UTF8.self))
            }
        }
        for (place, item) in made where (try? manager.attributesOfItem(atPath: place.path))?[.type] as? FileAttributeType == .typeRegular {
            try? manager.setAttributes([.modificationDate: item.date], ofItemAtPath: place.path)
            if let permissions = item.permissions { try? manager.setAttributes([.posixPermissions: Int(permissions | 0o400)], ofItemAtPath: place.path) }
        }
        // A link and a folder take the time of their making, which differs between the two runs, so no time of
        // theirs is compared; an entry's time is compared for files alone.
        var lines: [String] = []
        let zipped = Progress(totalUnitCount: 0)
        do {
            try manager.zipItem(at: source, to: archive, shouldKeepParent: input.skips, compressionMethod: method, progress: zipped)
            lines.append("zipped \(zipped.completedUnitCount)/\(zipped.totalUnitCount)")
        } catch {
            lines.append("zip refused \(Folder.described(error))")
        }
        let unzipped = Progress(totalUnitCount: 0)
        do {
            try manager.unzipItem(at: archive, to: out, progress: unzipped)
            lines.append("unzipped \(unzipped.completedUnitCount)/\(unzipped.totalUnitCount)")
        } catch {
            lines.append("unzip refused \(Folder.described(error))")
        }
        // The order of the entries is the order the file system lists, so they are sorted here.
        if let read = try? Archive(url: archive, accessMode: .read) {
            var entries: [String] = []
            for entry in read {
                var content = Data()
                _ = try? read.extract(entry) { content.append($0) }
                let permissions = (entry.fileAttributes[.posixPermissions] as? NSNumber)?.intValue ?? -1
                let time = entry.type == .file ? Folder.time(entry.fileAttributes[.modificationDate] as? Date) : "-"
                entries.append("\(entry.path) \(entry.type) \(String(permissions, radix: 8)) \(time) \(entry.checksum) \(entry.isCompressed) \(Streams.digest(content))")
            }
            lines += entries.sorted()
        }
        lines.append(Folder.tree(out))
        return lines.joined(separator: "\n")
    }
}
