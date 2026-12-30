# weichsel-ZIPFoundation

A fork of [weichsel/ZIPFoundation](https://github.com/weichsel/ZIPFoundation) 0.9.21: its API over rule.codes' packages. Not affiliated with weichsel.

The original is the work of weichsel, under the MIT licence, and is available at the link above. Its code in this fork keeps that licence and its notice (`LICENSE-MIT`). rule.codes' own code is under the AGPL 3.0 only, so the package as a whole is under the AGPL 3.0 (`LICENSE`), or under the [commercial licence](https://rule.codes/licence), which is not on sale yet.

The API of Thomas Zoechling's [ZIPFoundation](https://github.com/weichsel/ZIPFoundation) 0.9.21, over rule.codes.

Code that is written against the original builds against this package when its manifest changes the lines below. The module is still `ZIPFoundation`, and the original's own tests pass against it.

| The original's name | What gives it here |
|---|---|
| `Data.compress`, `Data.decompress`, and with them every compressed entry | the DEFLATE of rule.codes' [ietf-rfc-1951](https://github.com/rule-codes/ietf-rfc-1951), on every platform. The original uses zlib on Linux and Apple's Compression framework on Apple platforms; this package needs neither |
| `Data.crc32`, `Entry.checksum` | the CRC-32 of rule.codes' [crc](https://github.com/rule-codes/crc) |
| `Entry.type` and the permissions in `Entry.fileAttributes` | the Unix mode of rule.codes' [iso-21320-1](https://github.com/rule-codes/iso-21320-1) |
| `Archive`, `Entry`, `FileManager.zipItem`, `FileManager.unzipItem` and `Progress` | the original's code. It works on a file in place, without `async`, and reads archives that the types of iso-21320-1 refuse: names that are not UTF-8, impossible dates, headers and descriptors that contradict the directory |

```swift
// The original
.package(url: "https://github.com/weichsel/ZIPFoundation.git", .upToNextMinor(from: "0.9.21"))
.product(name: "ZIPFoundation", package: "ZIPFoundation")

// This fork
.package(url: "https://github.com/rule-forks/weichsel-ZIPFoundation", branch: "main")
.product(name: "ZIPFoundation", package: "weichsel-ZIPFoundation")
```

On Apple platforms the manifest also declares at least version 27 for each platform it builds for, because this package does:

```swift
platforms: [.macOS("27.0"), .iOS("27.0")]
```

SwiftPM names a package by the last part of its URL, so the `package:` name changes in every product the manifest takes from it. A target that takes the original by the name `"ZIPFoundation"` alone also changes to `.product(…)` as above: SwiftPM accepts the short name only where the package has the product's name.

Where another dependency still takes the original, the root package also sets a mirror, with the original's URL exactly as that dependency writes it, `.git` included:

```sh
swift package config set-mirror --original https://github.com/weichsel/ZIPFoundation.git --mirror https://github.com/rule-forks/weichsel-ZIPFoundation
```

This works for a dependency that writes `.product(name: "ZIPFoundation", package: "ZIPFoundation")`. It does not work for one that writes `"ZIPFoundation"` alone, because SwiftPM then finds no package of that name; that dependency must change its manifest first. Without a mirror SwiftPM refuses two packages with the same module.

On Apple platforms a mirror helps only where the package that takes the original declares version 27 too: SwiftPM refuses a package that depends on one with a higher minimum version than its own. Most libraries declare a lower one, and such a library needs a fork of its own before it can stand beside this one there. Linux has no such limit.

Name the branch `main`: there are no version tags until rule.codes' packages have theirs. It builds with Swift 6.4 for Linux and for macOS, iOS, tvOS, watchOS and visionOS 27. The original also builds with older versions of Swift, and for Android and Windows; those are not checked here. CocoaPods, Carthage and the Xcode project of the original are not part of this fork.

DEFLATE and the checksum are Swift code here, which a debug build does not optimize: there they take many times as long as the original's zlib. A release build has no such gap.

## What differs from the original

`Tests/Same Input` gives this package and the original the same input. It finds three differences:

- input `what a refused extraction has written`: both refuse the damaged entry, but have given the consumer or written to the file different numbers of its bytes by then, and `Progress` counts those bytes. rule.codes' DEFLATE refuses a distance or a length as soon as the bits read make it impossible; the original's zlib and Apple's Compression notice the fault at another byte.
- input `a stored block whose two lengths disagree` on macOS: RFC 1951 (3.2.4) writes the length of a stored block twice, the second time as its complement. Where the two disagree the stream is damaged, and this package refuses it, as zlib and the original on Linux do. Apple's Compression, which the original uses on Apple platforms, does not compare them and gives the bytes.
- input `a dynamic block whose code lengths form no code` on macOS: RFC 1951 (3.2.2 and 3.2.7) builds each Huffman code of a block from the lengths of its codes, for at most 286 literals and lengths. Lengths that give more codes than there is room for, or leave codes without a symbol, form no such code. This package refuses the block, as zlib and the original on Linux do; Apple's Compression decodes it to bytes that nobody wrote.

No rule.codes package depends on this one.

## Notice

The names, the tests and the code marked above as the original's are Thomas Zoechling's and the ZIP Foundation project authors', under the MIT licence in `LICENSE-MIT`. Each file that comes from the original keeps its header.

## License

- rule.codes' own code: the AGPL 3.0 only (`LICENSE`), or the [commercial licence](https://rule.codes/licence), which is not on sale yet.
- The original's code: the MIT licence (`LICENSE-MIT`).
