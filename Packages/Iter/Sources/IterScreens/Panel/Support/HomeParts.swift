import SwiftUI
import IterFeatures
import IterModel
import IterUI

// Parts of Home that the kit does not have: the Next Trip card (its three fact columns have stated shares, not equal ones), the folder
// row, and the sidebar's denser rows. All are built from the kit's text, tokens and `ModuleCard`.

/// The Next Trip card (DESIGN 2.1): the overline "Next Trip" and, trailing, what the countdown counts to; the trip's name in serif and the
/// countdown trailing; a hairline; then Dates, Stops and the first stop on shares of the width, 30% / 16% / 54%, because the third holds a
/// place name. Every figure is the model's: `NextTripStart` is the scheduler's number for the first stop, the same one the trip shows.
struct NextTripCard: View {
    var trip: TripRow
    var start: NextTripStart?
    var now: Date
    var today: LocalDay
    var action: () -> Void

    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var typeSize

    /// The trailing overline, by case (DESIGN 2.1): no start place "First stop in"; a start place and a routed drive "Leave in"; a straight-line
    /// drive "Leave in about"; a start place and no drive time yet "First stop in".
    private var overline: String {
        guard let start, start.target != nil else { return String(localized: "Starts", locale: locale, comment: "Next Trip card: the trip has no time to count to") }
        switch start.counts {
        case .firstStop: return String(localized: "First stop in", locale: locale, comment: "Next Trip card: the countdown counts to the first stop")
        case .leave:
            return start.driveIsEstimate
                ? String(localized: "Leave in about", locale: locale, comment: "Next Trip card: the countdown counts to leaving, resting on a guessed drive")
                : String(localized: "Leave in", locale: locale, comment: "Next Trip card: the countdown counts to leaving")
        }
    }

    /// The countdown: whole minutes, rounded down (a countdown does not round up to a minute that has not come). Past the target: "now".
    private var countdown: String? {
        guard let start, let minutes = start.minutesRemaining(at: now) else { return nil }
        return TimeText.countdownNumber(TimeInterval(max(minutes, 0)) * 60, locale: locale)
    }

    private var dates: String { TimeText.dateRange(from: trip.startDay, to: trip.endDay, today: today, locale: locale) }

    /// "First stop · 3:44 PM tomorrow": the label of the third pair, from `arriveBy` in the stop's own zone.
    private var firstStopLabel: String {
        let first = String(localized: "First stop", locale: locale, comment: "Next Trip card: label of the first stop's pair")
        guard let start, let arrive = start.arriveBy else { return first }
        let zone = TimeZone(identifier: start.zoneIdentifier) ?? .gmt
        let when = TimeText.timeWithDay(arrive, in: zone, now: now, locale: locale)
        return String(localized: "\(first) · \(when)", locale: locale, comment: "Next Trip card: the first stop and when you must be there, e.g. First stop · 3:44 PM tomorrow")
    }

    var body: some View {
        Button(action: action) {
            IterUI.ModuleCard {
                VStack(alignment: .leading, spacing: 8) {
                    headerLines
                    Rectangle().fill(IterTone.separator).frame(height: IterStroke.hairline).accessibilityHidden(true)
                    facts
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder private var headerLines: some View {
        let nextTrip = Text("Next Trip").font(IterFont.footnoteSemibold).foregroundStyle(IterText.secondary)
        let over = Text(overline).font(IterFont.footnoteSemibold).foregroundStyle(IterText.secondary)
        let name = Text(trip.name).font(IterFont.nameSmall).foregroundStyle(IterText.primary)
        if typeSize >= .accessibility1 {
            // The countdown goes under the name (DESIGN 9).
            VStack(alignment: .leading, spacing: 4) {
                nextTrip
                name.fixedSize(horizontal: false, vertical: true)
                over
                if let countdown { Text(countdown).font(IterFont.timeLarge.weight(.bold)).foregroundStyle(IterText.primary) }
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) { nextTrip; Spacer(minLength: 8); over }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    name.lineLimit(2).minimumScaleFactor(1)
                    Spacer(minLength: 8)
                    if let countdown { Text(countdown).font(IterFont.timeLarge.weight(.bold)).foregroundStyle(IterText.primary).lineLimit(1).fixedSize() }
                }
            }
        }
    }

    private var facts: some View {
        let pairs: [(label: String, value: String)] = [
            (String(localized: "Dates", locale: locale), dates),
            (String(localized: "Stops", locale: locale), trip.stopCount.formatted(.number.locale(locale))),
            (firstStopLabel, start?.stopName ?? "–"),
        ]
        return Group {
            if typeSize >= .accessibility1 {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(pairs.enumerated()), id: \.offset) { _, p in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(p.label).font(IterFont.caption).foregroundStyle(IterText.secondary)
                            Spacer(minLength: 8)
                            Text(p.value).font(IterFont.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(IterText.primary).multilineTextAlignment(.trailing)
                        }
                    }
                }
            } else {
                SharedWidthRow(shares: [0.30, 0.16, 0.54], spacing: 8) {
                    ForEach(Array(pairs.enumerated()), id: \.offset) { _, p in
                        VStack(alignment: .leading, spacing: 0) {
                            Text(p.label).font(IterFont.caption).foregroundStyle(IterText.secondary).lineLimit(1)
                            Text(p.value).font(IterFont.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(IterText.primary)
                                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, minHeight: 37, alignment: .topLeading)
                    }
                }
            }
        }
    }

    private var spoken: String {
        var parts = ["Next Trip", trip.name]
        if let countdown { parts.append("\(overline) \(countdown)") }
        parts.append("\(dates), \(trip.stopCount) stops")
        if let start { parts.append("\(firstStopLabel), \(start.stopName)") }
        return parts.joined(separator: ". ")
    }
}

/// A row of children whose widths are stated shares of the width less the gaps (30% / 16% / 54%), each child proposed exactly its share.
/// When the last does not fit whole in its share (a 375 pt phone: "First stop · 3:44 PM tomorrow" is wider than 54% of the card), it moves to a
/// row of its own under the others, which keep their shares of the first row: nothing is cut and each row's columns stay aligned.
struct SharedWidthRow: Layout {
    var shares: [CGFloat]
    var spacing: CGFloat

    private func wraps(_ subviews: Subviews, total: CGFloat) -> Bool {
        let widths = columnWidths(total: total, count: subviews.count)
        return zip(subviews, widths).contains { $0.sizeThatFits(.unspecified).width > $1 + 0.5 }
    }

    /// The frames of every child in a row of `total` width: one row, or the head in the first and the last in a second.
    private func frames(_ subviews: Subviews, total: CGFloat) -> [CGRect] {
        guard subviews.count > 1, wraps(subviews, total: total) else {
            let widths = columnWidths(total: total, count: subviews.count)
            let height = zip(subviews, widths).map { $0.sizeThatFits(ProposedViewSize(width: $1, height: nil)).height }.max() ?? 0
            var x: CGFloat = 0
            return widths.map { w in defer { x += w + spacing }; return CGRect(x: x, y: 0, width: w, height: height) }
        }
        let head = subviews.count - 1
        let widths = columnWidths(total: total, count: head, normalised: true)
        let headHeight = zip(subviews.prefix(head), widths).map { $0.sizeThatFits(ProposedViewSize(width: $1, height: nil)).height }.max() ?? 0
        var x: CGFloat = 0
        var out = widths.map { w in defer { x += w + spacing }; return CGRect(x: x, y: 0, width: w, height: headHeight) }
        let last = subviews[head].sizeThatFits(ProposedViewSize(width: total, height: nil)).height
        out.append(CGRect(x: 0, y: headHeight + spacing, width: total, height: last))
        return out
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? 0
        return CGSize(width: w, height: frames(subviews, total: w).map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (s, f) in zip(subviews, frames(subviews, total: bounds.width)) {
            s.place(at: CGPoint(x: bounds.minX + f.minX, y: bounds.minY + f.minY), anchor: .topLeading, proposal: ProposedViewSize(width: f.width, height: f.height))
        }
    }

    private func columnWidths(total: CGFloat, count: Int, normalised: Bool = false) -> [CGFloat] {
        let usable = max(0, total - spacing * CGFloat(max(count - 1, 0)))
        let share = { (i: Int) in shares.indices.contains(i) ? shares[i] : 1 / CGFloat(max(count, 1)) }
        let sum = normalised ? (0..<count).reduce(0) { $0 + share($1) } : 1
        return (0..<count).map { usable * share($0) / sum }
    }
}
