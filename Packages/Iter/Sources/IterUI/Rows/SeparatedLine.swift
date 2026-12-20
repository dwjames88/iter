import SwiftUI

/// A second line of a row made of parts joined by " · " ("38 min drive · Canyonlands National Park, UT"). Nothing in it is ever cut off.
///
/// On one line when it fits. When it does not it breaks **after the first part** and not inside it: the first part, the one the row
/// exists to show ("38 min drive"), stands whole on its own line, and the rest ("Canyonlands National Park, UT") wraps under it
/// as far as it needs, with no separator left dangling at the start or end of a line. The first part is set in no-break spaces so
/// it is never split when the column is narrower than it.
struct SeparatedLine: View {
    let line: String
    var font: Font
    var style: AnyShapeStyle

    var body: some View {
        let parts = Self.parts(line)
        ViewThatFits(in: .horizontal) {
            Text(line).font(font).foregroundStyle(style).fixedSize()
            VStack(alignment: .leading, spacing: 0) {
                Text(parts.lead).font(font).foregroundStyle(style)
                if let rest = parts.rest { Text(rest).font(font).foregroundStyle(style) }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// The first part with its spaces made no-break, and the rest as it was written (nil when there is only one part).
    static func parts(_ line: String) -> (lead: String, rest: String?) {
        guard let separator = line.range(of: " · ") else { return (line, nil) }
        return (line[..<separator.lowerBound].replacingOccurrences(of: " ", with: "\u{00A0}"), String(line[separator.upperBound...]))
    }
}
