import Foundation

/// Settings' Download everything: what the database hands back, laid out to be read, and
/// the file it goes in.
public enum Export {
    /// throws rather than hand over a file that isn't your log
    public static func pretty(_ data: Data) throws -> Data {
        let o = try JSONSerialization.jsonObject(with: data)
        guard let all = o as? [String: Any], all["profile"] is [String: Any] else {
            throw RoomsError.message("That didn't download. Try again in a moment.")
        }
        return try JSONSerialization.data(withJSONObject: all, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }

    public static func fileName(today: String) -> String { "print-run-\(today).json" }
}
