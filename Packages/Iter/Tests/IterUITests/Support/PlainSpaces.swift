import Foundation

/// A string with the system's special spaces folded to plain ones: durations carry a no-break space between a number and its unit
/// (DESIGN 4.4), times a narrow no-break space before AM and PM, ranges thin spaces. A test compares the words, not the spacing.
func plainSpaces(_ s: String) -> String {
    s.replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\u{2009}", with: " ").replacingOccurrences(of: "\u{00A0}", with: " ")
}
