import Foundation
import ZIPFoundation

/// Fork and original have the same module names, so one program cannot load both. Each side therefore asks the
/// other side's program, which `rule codes fork input` builds beside it, to read what this side wrote.
enum Peer {
    /// Answers one line for each file named on standard input.
    static func serve() {
        while let line = readLine() {
            let words = line.split(separator: "\t").map(String.init)
            guard words.count == 4, let buffer = Int(words[2]) else { break }
            print(Data(read(words[0], URL(fileURLWithPath: words[1]), buffer, words[3] == "true").utf8).base64EncodedString())
            fflush(nil)
        }
    }

    private static func read(_ kind: String, _ file: URL, _ buffer: Int, _ skips: Bool) -> String {
        do {
            if kind == "stream" { return try Streams.decompress(Data(contentsOf: file), buffer, skips) }
            return Reading.described(try Archive(url: file, accessMode: .read), buffer, skips)
        } catch {
            return "refused \(Folder.described(error))"
        }
    }

    nonisolated(unsafe) private static var process: (input: FileHandle, output: FileHandle, run: Process)?

    private static func asked(_ kind: String, _ file: URL, _ buffer: Int, _ skips: Bool) -> String {
        if process?.run.isRunning != true {
            let own = CommandLine.arguments[0]
            let other = own.contains("/original/.build/")
                ? own.replacingOccurrences(of: "/original/.build/", with: "/fork/.build/")
                : own.replacingOccurrences(of: "/fork/.build/", with: "/original/.build/")
            // Without the other side the text names this side's program, so the two differ and the run is red.
            guard other != own, FileManager.default.isExecutableFile(atPath: other) else { return "no other side beside \(own)" }
            let (run, input, output) = (Process(), Pipe(), Pipe())
            run.executableURL = URL(fileURLWithPath: other)
            run.arguments = ["--peer"]
            run.standardInput = input
            run.standardOutput = output
            guard (try? run.run()) != nil else { return "the other side of \(own) does not start" }
            process = (input.fileHandleForWriting, output.fileHandleForReading, run)
        }
        process!.input.write(Data("\(kind)\t\(file.path)\t\(buffer)\t\(skips)\n".utf8))
        var line = Data()
        while true {
            let byte = process!.output.readData(ofLength: 1)
            if byte.isEmpty {
                process = nil
                return "the other side of \(CommandLine.arguments[0]) ended"
            }
            if byte[byte.startIndex] == 0x0A { break }
            line.append(byte)
        }
        return String(decoding: Data(base64Encoded: line) ?? Data(), as: UTF8.self)
    }

    /// What this side writes, as this side reads it and as the other reads it. Both sides give the same text when
    /// each reads what the other wrote as the writer itself does.
    static func exchange(_ input: Case) throws -> String {
        // Under `rule codes fork eval` there is no other side to ask, and its process is no part of the cost.
        if CommandLine.arguments.contains("--measure") { return "" }
        let folder = try Folder()
        defer { folder.remove() }
        let stream = folder.url.appendingPathComponent("stream")
        try Streams.compressed(input.bytes, input.buffer).stream.write(to: stream)
        let file = folder.url.appendingPathComponent("archive.zip")
        do {
            let archive = try Archive(url: file, accessMode: .create)
            Changing.changed(input, archive) { _ in }
        }
        return [("stream", stream), ("archive", file)].map { kind, place in
            let own = read(kind, place, input.buffer, input.skips)
            let other = asked(kind, place, input.buffer, input.skips)
            return own == other ? own : "the writer reads:\n\(own)\nthe other reads:\n\(other)"
        }.joined(separator: "\n")
    }
}
