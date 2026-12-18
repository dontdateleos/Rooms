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

    /// The clay heads (the owner's set of eight) stand in for the characters: one per
    /// colourway, so everyone keeps the one their colourway gives them and the web app's saved
    /// picks still mean something. Picking a head picks its colourway.
    public static let heads = ["Moon", "Block", "Arch", "Quiff", "Drop", "Bob", "Bloom", "Stack"]
    /// each head's own background, for the things drawn round it (your page's cover)
    public static let headHexes = ["#0022E3", "#F9DBB9", "#481142", "#0C3A1E", "#DD4F0A", "#014F5C", "#670A22", "#FC9C6D"]
    public var head: Int { colourway % Blob.heads.count }
    public var headName: String { Blob.heads[head] }
    public var headHex: String { Blob.headHexes[head] }
    /// whether the head's background is light enough for dark writing on it
    public var headIsLight: Bool { [1, 7].contains(head) }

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
