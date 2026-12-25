import Foundation

if CommandLine.arguments.contains("--peer") {
    Peer.serve()
} else {
    Same(
        make: Case.init,
        show: \.shown,
        causes: [
            ("what a refused extraction has written", { var input = $0; input.leftovers = false; return input }),
            ("a stored block whose two lengths disagree", { $0.mended(.storedLengths) }),
            ("a dynamic block whose code lengths form no code", { $0.mended(.codeLengths) }),
        ],
        operations: [
            ("checksum", { Streams.checksum($0.bytes, $0.buffer) }),
            ("compress and decompress", { try Streams.round($0.bytes, $0.buffer) }),
            ("decompress", { try Streams.decompress($0.stream, $0.buffer, $0.skips) }),
            ("read an archive in memory", { try Reading.memory($0) }),
            ("read an archive on disk", { try Reading.disk($0) }),
            ("unzip an archive", { try Reading.unzipped($0) }),
            ("change an archive", { try Changing.plan($0) }),
            ("zip and unzip a tree", { try Changing.tree($0) }),
            ("read what the other wrote", { try Peer.exchange($0) }),
        ]
    ).run()
}
