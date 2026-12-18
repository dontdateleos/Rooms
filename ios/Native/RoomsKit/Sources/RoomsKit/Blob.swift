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

    public static let getups = ["Astronaut", "Headphones", "Beanie", "Ghost", "Doorway", "3D glasses", "Cap", "Books",
                                "Cat ears", "Flower", "Clapper", "Controller", "Popcorn", "Jelly", "Reader", "Devil"]
    public static let colourways = ["Bear", "Cloud", "Ink", "Plum", "Moss", "Sky", "Berry", "Cocoa"]
    /// only the simple outfits are offered; one that's since been taken away swaps for one of these
    public static let keep = [0, 1, 2, 3, 5, 6]
    public static let boxes: [(name: String, hex: String)] = [("Tangerine", "#FC7E31"), ("Butter", "#FDC853"), ("Blush", "#FDA3A8"),
                                                               ("Powder", "#91C6F8"), ("Mint", "#B0DFC1")]

    public init(colourway: Int, getup: Int, box: Int) { self.colourway = colourway; self.getup = getup; self.box = box }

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
    }

    public init(_ p: Profile) { self.init(profileId: p.id, handle: p.handle, avatar: p.avatar) }

    /// the picture's file name, without .webp
    public var imageName: String { "c\(colourway)-\(getup)" }
    public var name: String { Blob.getups[getup] }
    public var boxHex: String { Blob.boxes[box].hex }

    /// The clay heads (the owner's set of sixteen) are the characters now: nothing else to
    /// pick. A head is kept in the same saved "colourway-getup" the web app reads: colourway
    /// is the head's place in its row of eight, and the first or second simple outfit says
    /// which row. So everyone already has a head, and the web app's saves still parse.
    public static let heads = ["Moon", "Block", "Shroom", "Swirl", "Drop", "Nose", "Arch", "Wave",
                               "Bob", "Zigzag", "Bloom", "Spool", "Coil", "Quiff", "Curl", "Stack"]
    /// each head's own background, for the things drawn round it (your page's cover)
    public static let headHexes = ["#001EE6", "#F7DCBD", "#153B16", "#040F45", "#E4510D", "#013D4E", "#4F0D45", "#4D053B",
                                   "#014A5C", "#000BD8", "#710527", "#D97D02", "#B33211", "#04351D", "#7E042E", "#FEAB7E"]
    public var head: Int {
        let row = (Blob.keep.firstIndex(of: getup) ?? 0) % 2
        return (colourway % 8) + 8 * row
    }
    /// the saved form of a head
    public static func of(head h: Int) -> Blob {
        let h = ((h % heads.count) + heads.count) % heads.count
        return Blob(colourway: h % 8, getup: keep[h / 8], box: 0)
    }
    public var headName: String { Blob.heads[head] }
    public var headHex: String { Blob.headHexes[head] }
    /// whether the head's background is light enough for dark writing on it
    public var headIsLight: Bool { [1, 11, 15].contains(head) }
    /// how far down each head's eyes sit (0 top, 1 bottom): where they close to when it blinks
    /// (tools/head-eyes.py finds them)
    public static let eyeLines = [0.369, 0.43, 0.632, 0.474, 0.33, 0.433, 0.4, 0.476,
                                  0.427, 0.285, 0.422, 0.484, 0.348, 0.503, 0.608, 0.313]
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
