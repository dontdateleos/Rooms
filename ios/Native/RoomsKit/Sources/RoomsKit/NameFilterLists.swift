// The word lists the old web app used, brought over once by a script. That app is gone, so this file is the source now.
// The bundled floor of the word filter (see "THE RULE" around willNotPost in index.html).
enum NameFilterLists {
    static let nope: [String] = [
        "n[i1!]+gg?[e3]+r",
        "n[i1!]+gg?a",
        "f[a@4]+gg?[o0]+t",
        "k[i1!]+k[e3]",
        "sp[i1!]+ck",
        "ch[i1!]+nk",
        "tr[a@4]+nn[yie]+",
        "r[e3]+t[a@4]+rd",
        "c[o0]+[o0]+n[s]?\\b",
        "w[e3]+tb[a@4]+ck",
        "g[o0]+[o0]+k\\b",
        "b[e3]+[a@4]+n[e3]+r\\b"
    ]
    static let foul: [String] = [
        "\\bc+u+n+t+(s|y|ish)?\\b",
        "\\b(bull|horse|dog|bat|ape|dip)?s+h+i+t+(e|s|y|ty|ter|ting|ed|head|hole|bag|faced)?\\b",
        "\\bb+i+t+c+h+(es|y|in|ing|ed)?\\b",
        "\\bb+a+s+t+a+r+d+s?\\b",
        "\\bw+a+n+k+(er|ers|ing|ed|s)?\\b",
        "\\bt+w+a+t+s?\\b",
        "\\bb+o+l+l+o+c+k+(s|ed|ing)?\\b",
        "\\bp+i+s+s+(ed|ing|er|es|take)?\\b",
        "\\b(ars|ass)e?(hole|holes|wipe|hat|clown)\\b",
        "\\barses?\\b",
        "\\bwh+o+r+e+(s|house)?\\b",
        "\\bsluts?\\b",
        "\\bdouche(bag)?s?\\b",
        "\\bpricks?\\b",
        "\\bdick(head|heads|face|wad|weed)\\b",
        "\\bcock(head|sucker|suckers|face)\\b",
        "\\bjerk\\s*off\\b",
        "\\bsc+u+m+bag+s?\\b"
    ]
    static let name: [String] = [
        "\\b(mother|cluster)?f+u+c+k+(s|er|ers|ing|in|ed|up|ups|off|wit|wits|face|head|tard|tards)?\\b",
        "\\bf+u+k+(s|ing|er)?\\b",
        "\\bfck\\b",
        "\\bstfu\\b"
    ]
    static let naked: [String] = [
        "cunt",
        "shit",
        "bitch",
        "bastard",
        "wank",
        "twat",
        "bollock",
        "arsehole",
        "asshole",
        "whore",
        "slut",
        "douche",
        "prick",
        "dickhead",
        "cocksucker",
        "scumbag"
    ]
    static let nakedF: [String] = [
        "fuck"
    ]
    static let innocent = "scunthorpe|penistone|lightwater|shiitake|pissarro|assassin|mishit|prickly"
}
