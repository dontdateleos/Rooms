/// A character's eyes, for its blink: where they sit on the tile's 100 grid, the colour of the
/// lid that comes down over them and the colour of the little closed-eye curve (blobLids in
/// index.html).
public struct Eyes: Sendable, Equatable {
    public struct Spot: Sendable, Equatable { public var x, y, rx, ry: Double }
    public var lid: String
    public var eye: String
    public var spots: [Spot]

    public static func of(_ b: Blob) -> Eyes? { parse(BlobEyes.table["\(b.colourway)-\(b.getup)"]) }

    static func parse(_ s: String?) -> Eyes? {
        guard let parts = s?.split(separator: "|").map(String.init), parts.count >= 3 else { return nil }
        let spots = parts.dropFirst(2).compactMap { p -> Spot? in
            let n = p.split(separator: ",").compactMap { Double($0) }
            return n.count == 4 ? Spot(x: n[0], y: n[1], rx: n[2], ry: n[3]) : nil
        }
        return spots.isEmpty ? nil : Eyes(lid: parts[0], eye: parts[1], spots: spots)
    }
}
