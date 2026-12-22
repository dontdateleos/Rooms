import Foundation

/// The characters (the new look's avatars): one blob in a get-up and a colourway, a cut-out
/// image icons/blob/c{colourway}-{getup}.webp standing in a box of one of five colours.
/// Whoever hasn't picked gets one made from their id, so it never changes.
/// Ported from blobOf, blobBg and avHash in index.html; Reference.swift checks they agree.
public struct Blob: Hashable, Sendable {  // "Character" would shadow Swift's own
    public var colourway: Int
    public var getup: Int
    /// index into Blob.boxes
    public var box: Int
    /// which of the four inks the head is printed in (Blob.inks); saved as tbg 10-13, which
    /// the web app reads as "not picked" and so leaves alone
    public var ink: Int

    public static let getups = ["Astronaut", "Headphones", "Beanie", "Ghost", "Doorway", "3D glasses", "Cap", "Books",
                                "Cat ears", "Flower", "Clapper", "Controller", "Popcorn", "Jelly", "Reader", "Devil"]
    public static let colourways = ["Bear", "Cloud", "Ink", "Plum", "Moss", "Sky", "Berry", "Cocoa"]
    /// only the simple outfits are offered; one that's since been taken away swaps for one of these
    public static let keep = [0, 1, 2, 3, 5, 6]
    public static let boxes: [(name: String, hex: String)] = [("Tangerine", "#FC7E31"), ("Butter", "#FDC853"), ("Blush", "#FDA3A8"),
                                                               ("Powder", "#91C6F8"), ("Mint", "#B0DFC1")]

    public init(colourway: Int, getup: Int, box: Int, ink: Int? = nil) {
        self.colourway = colourway; self.getup = getup; self.box = box
        self.ink = 0
        self.ink = ink ?? Blob.defaultInks[head]
    }

    public init(profileId: String?, handle: String?, avatar: Avatar?) {
        let id = profileId ?? ""
        let seed = Blob.hash(id.isEmpty ? (handle ?? "") : id)
        let (c, k) = Blob.blobOf(avatar?.blob, seed: seed)
        colourway = c; getup = k
        if let t = avatar?.tbg, t >= 0, t < Blob.boxes.count { box = t }
        else {
            let t = (seed >> 9) % Blob.boxes.count
            box = (c == 4 && t == 4) || (c == 5 && t == 3) ? (t + 1) % Blob.boxes.count : t
        }
        ink = 0
        if let t = avatar?.tbg, Blob.inkBase..<(Blob.inkBase + Blob.inks.count) ~= t { ink = t - Blob.inkBase }
        else { ink = Blob.defaultInks[head] }
    }

    public init(_ p: Profile) { self.init(profileId: p.id, handle: p.handle, avatar: p.avatar) }

    /// the picture's file name, without .webp
    public var imageName: String { "c\(colourway)-\(getup)" }
    public var name: String { Blob.getups[getup] }
    public var boxHex: String { Blob.boxes[box].hex }

    /// The heads (the owner's set of sixteen, flat and hand-cut now) are the characters now: nothing else to
    /// pick. A head is kept in the same saved "colourway-getup" the web app reads: colourway
    /// is the head's place in its row of eight, and the first or second simple outfit says
    /// which row. So everyone already has a head, and the web app's saves still parse.
    public static let heads = ["Moon", "Block", "Shroom", "Swirl", "Drop", "Nose", "Arch", "Wave",
                               "Bob", "Zigzag", "Bloom", "Spool", "Coil", "Quiff", "Curl", "Stack"]
    /// the four inks, as on the site: a head is printed in one of them
    public static let inks = ["Orange", "Blue", "Yellow", "Paper"]
    public static let inkHexes = ["#FF5B1C", "#2D69FE", "#FFC21C", "#E4DCCA"]
    /// tbg values from here up are inks, not the old box colours
    public static let inkBase = 10
    /// the ink each head was drawn in, for anyone who hasn't picked one (Paper is the art's black)
    public static let defaultInks = [3, 0, 1, 2, 3, 0, 1, 2, 0, 1, 2, 3, 0, 1, 2, 3]
    public var inkHex: String { Blob.inkHexes[ink] }
    public var inkName: String { Blob.inks[ink] }
    /// the saved tbg for this ink
    public var inkTbg: Int { Blob.inkBase + ink }
    public var head: Int {
        let row = (Blob.keep.firstIndex(of: getup) ?? 0) % 2
        return (colourway % 8) + 8 * row
    }
    /// the saved form of a head, in an ink (or the one it was drawn in)
    public static func of(head h: Int, ink: Int? = nil) -> Blob {
        let h = ((h % heads.count) + heads.count) % heads.count
        return Blob(colourway: h % 8, getup: keep[h / 8], box: 0, ink: ink.map { (($0 % inks.count) + inks.count) % inks.count })
    }
    public var headName: String { Blob.heads[head] }
    /// how far down each head's eyes sit (0 top, 1 bottom): where they close to when it blinks
    /// (measured from the flat heads' eye layers)
    public static let eyeLines = [0.307, 0.339, 0.607, 0.476, 0.243, 0.369, 0.346, 0.457,
                                  0.367, 0.217, 0.407, 0.394, 0.285, 0.497, 0.607, 0.211]
    public var eyeLine: Double { Blob.eyeLines[head] }

    static func blobOf(_ blob: String?, seed: Int) -> (Int, Int) {
        if let blob {
            let parts = blob.split(separator: "-", omittingEmptySubsequences: false)
            if parts.count == 2, parts[0].count == 1, (1...2).contains(parts[1].count),
               let c = Int(parts[0]), let k = Int(parts[1]), c < colourways.count, k < getups.count {
                return (c, keep.contains(k) ? k : keep[k % keep.count])
            }
        }
        return ((seed >> 4) % colourways.count, keep[seed % keep.count])
    }

    /// FNV-1a over the string's characters, the way avHash does it in JavaScript
    /// (32-bit signed multiply, then the absolute value)
    public static func hash(_ s: String) -> Int {
        let str = s.isEmpty ? "?" : s
        var h: Int32 = Int32(bitPattern: 2166136261)
        for ch in str {
            // charCodeAt(0) of each code point: its first UTF-16 unit
            let unit = Int32(String(ch).utf16.first ?? 0)
            h ^= unit
            h = h &* 16777619
        }
        return h == Int32.min ? 2147483648 : Int(abs(h))
    }
}
