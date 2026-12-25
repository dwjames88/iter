import Foundation

/// How a pair's words are drawn (FactPairs): where a line may break and what a column must hold.
///
/// The rule (DESIGN 4.6 and the 24 Dec rulings): a pair's label is one whole line; a value is one whole line, except that a time's zone ("PDT" in "12:18 PM PDT") may drop to
/// a line of its own, never the time's "PM" with it; a caption wraps only at a space between whole words, and never between a number and its unit ("1 unpriced").
public enum FactText {
    /// A trailing time zone: an all-capitals token of two to five letters (not AM or PM) after a time ("8:47 PM MST", "20:47 MST"). `head` is the text without it.
    public static func zoneSplit(_ text: String) -> (head: String, zone: String?) {
        guard let space = text.lastIndex(of: " ") else { return (text, nil) }
        let tail = text[text.index(after: space)...], head = text[..<space]
        guard (2...5).contains(tail.count), tail.allSatisfy({ $0.isASCII && $0.isLetter && $0.isUppercase }), tail != "AM", tail != "PM", head.contains(":") else { return (text, nil) }
        return (String(head), String(tail))
    }

    /// The text as it is drawn: a number and the letters after it (its unit, or AM and PM) are joined by a no-break space, so a line never parts them; a trailing zone keeps its
    /// plain space, the one place a value may break. Spaces that are already no-break (the formatters' own) stay as they are.
    public static func display(_ text: String) -> String {
        let (head, zone) = zoneSplit(text)
        let joined = head.replacing(/(\d) (?=\p{L})/) { "\($0.1)\u{00A0}" }
        return zone.map { joined + " " + $0 } ?? joined
    }

    /// The runs of a text between plain spaces: what a line may break between. A no-break space (or a narrow one) keeps its two words in one run.
    public static func runs(_ text: String) -> [String] { text.split(separator: " ").map(String.init) }
}
