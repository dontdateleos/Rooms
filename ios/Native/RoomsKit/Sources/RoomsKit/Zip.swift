import Foundation
#if canImport(Compression)
import Compression

/// What's inside a zip, for the logs other apps hand over as one. Just enough of the format for
/// those: stored and deflated files, read by the list at its end. Not zip64, and nothing locked.
public enum Zip {
    public struct File: Sendable { public var name: String; public var data: Data }

    public static func isZip(_ d: Data) -> Bool { d.count > 22 && d.prefix(4).elementsEqual([0x50, 0x4B, 0x03, 0x04]) }

    /// the files whose names `want` likes; anything broken, or bigger than `limit`, is left out
    public static func files(_ data: Data, limit: Int = 40_000_000, want: (String) -> Bool) -> [File] {
        let b = [UInt8](data)
        func n(_ at: Int, _ size: Int) -> Int {
            guard at >= 0, at + size <= b.count else { return -1 }
            return (0..<size).reduce(0) { $0 | Int(b[at + $1]) << (8 * $1) }
        }
        // the end record is in the last 64K, after any comment
        guard b.count >= 22, let end = stride(from: b.count - 22, through: max(0, b.count - 65_557), by: -1).first(where: { n($0, 4) == 0x0605_4B50 }) else { return [] }
        var at = n(end + 16, 4), out: [File] = []
        for _ in 0..<n(end + 10, 2) {
            guard n(at, 4) == 0x0201_4B50 else { break }
            let locked = n(at + 8, 2) & 1 == 1, method = n(at + 10, 2)
            let packed = n(at + 20, 4), full = n(at + 24, 4)
            let nameLength = n(at + 28, 2), local = n(at + 42, 4)
            guard nameLength >= 0, at + 46 + nameLength <= b.count else { break }
            let name = String(decoding: b[(at + 46)..<(at + 46 + nameLength)], as: UTF8.self)
            let next = at + 46 + nameLength + max(0, n(at + 30, 2)) + max(0, n(at + 32, 2))
            defer { at = next }
            guard !locked, full > 0, full <= limit, packed > 0, want(name), n(local, 4) == 0x0403_4B50 else { continue }
            let start = local + 30 + n(local + 26, 2) + n(local + 28, 2)
            guard start + packed <= b.count else { continue }
            let bytes = Array(b[start..<(start + packed)])
            if method == 0 { out.append(File(name: name, data: Data(bytes))); continue }
            guard method == 8 else { continue }
            var plain = [UInt8](repeating: 0, count: full)
            let got = compression_decode_buffer(&plain, full, bytes, packed, nil, COMPRESSION_ZLIB)
            if got == full { out.append(File(name: name, data: Data(plain))) }
        }
        return out
    }
}
#endif
