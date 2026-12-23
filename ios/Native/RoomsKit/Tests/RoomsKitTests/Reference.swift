// What the old web app's own functions answered, recorded before it was removed. The tests hold the Swift to these.
@testable import RoomsKit

enum Reference {
    /// starNum(0...10)
    static let stars: [String] = ["0","½","1","1½","2","2½","3","3½","4","4½","5"]
    /// avHash, blobOf and blobBg for these people
    static let characters: [(id: String, handle: String, blob: String?, tbg: Int?, hash: Int, colourway: Int, getup: Int, box: Int)] = [
        ("me", "jord", nil, nil, 1747856039, 2, 6, 1),
        ("u-mo", "mo", nil, nil, 1282890915, 2, 3, 1),
        ("u-ali", "ali", nil, nil, 1748569399, 3, 1, 4),
        ("u-cass", "cass", nil, nil, 534045651, 5, 3, 2),
        ("u-rue", "rue", nil, nil, 458569071, 6, 3, 2),
        ("u-juno", "juno", nil, nil, 1044478923, 4, 3, 2),
        ("u-pip", "pip", nil, nil, 1127297204, 3, 2, 2),
        ("0b5c2f8e-3d1a-4c7e-9f60-2a8d4e1b7c93", "someone", nil, nil, 75599210, 6, 2, 4),
        ("", "nobody_yet", nil, nil, 783932017, 7, 1, 2),
        ("x", "x", "3-4", 2, 49524601, 3, 5, 2),
        ("y", "y", "7-15", nil, 66302220, 7, 3, 1),
        ("z", "z", "9-1", 7, 15969363, 5, 3, 0)
    ]
    /// willNotPost and willNotName
    static let names: [(text: String, post: Bool, name: Bool)] = [
        ("heat", false, false),
        ("michael mann", false, false),
        ("a prickly character", false, false),
        ("from scunthorpe", false, false),
        ("shiitake risotto", false, false),
        ("assassin's creed", false, false),
        ("moby dick", false, false),
        ("what the fuck", false, true),
        ("f u c k", false, true),
        ("fuckit", false, true),
        ("sh1t", true, true),
        ("s.h.i.t", true, true),
        ("bitchin", true, true),
        ("bastards", true, true),
        ("pissarro", false, false),
        ("jord", false, false),
        ("rue_42", false, false),
        ("cocksucker", true, true),
        ("hitchcock", false, false),
        ("dickens", false, false)
    ]
    /// agreement(scores)
    static let agreement: [(scores: [Int], answer: Int?)] = [
        ([], nil),
        ([8], nil),
        ([8,8], 100),
        ([2,10], 0),
        ([6,7,8], 83),
        ([10,9,10,4], 56),
        ([1,10,1,10,5], 10),
        ([7,7,6,8,7,9], 83)
    ]
    /// progressOf({ at }, work)
    static let progress: [(at: String, kind: String, length: Int, season: Int?, episode: Int?, percent: Int?, page: Int?, of: Int?, next: String?, none: Bool)] = [
        ("S2 E4", "film", 120, 2, 4, nil, nil, nil, "S2 E5", false),
        ("s1e10", "film", 120, 1, 10, nil, nil, nil, "S1 E11", false),
        ("S 3  E 1", "film", 120, 3, 1, nil, nil, nil, "S3 E2", false),
        ("40%", "film", 120, nil, nil, 40, nil, nil, nil, false),
        ("120%", "film", 120, nil, nil, 100, nil, nil, nil, false),
        ("p. 310 of 496", "book", 496, nil, nil, 63, 310, 496, nil, false),
        ("12/48", "film", 120, nil, nil, 25, 12, 48, nil, false),
        ("310", "book", 496, nil, nil, 63, 310, 496, nil, false),
        ("page 100", "book", 496, nil, nil, 20, 100, 496, nil, false),
        ("pg 50", "book", 496, nil, nil, 10, 50, 496, nil, false),
        ("310", "film", 120, nil, nil, nil, nil, nil, nil, true),
        ("halfway", "book", 496, nil, nil, nil, nil, nil, nil, true),
        ("", "book", 496, nil, nil, nil, nil, nil, nil, true),
        ("0 of 0", "book", 496, nil, nil, nil, nil, nil, nil, true),
        ("p.248", "book", 496, nil, nil, 50, 248, 496, nil, false)
    ]
    /// roomPicks(The Pit, every kind) over the demo
    static let roomPicks: [(work: String, group: Double, mine: Double?, fans: [String], unseen: Int)] = [
        ("game:1", 9.393333, nil, ["me","u-cass"], 3),
        ("book:2", 9.270588, nil, ["me","u-ali"], 3),
        ("film:30", 8.681326, 9.399942, ["u-mo","u-cass"], 3),
        ("film:32", 8.610673, nil, ["me","u-cass"], 3),
        ("tv:30", 8.282667, 8.750000, ["u-mo"], 4)
    ]
}
