import IterFeatures
import IterUI
import SwiftUI

/// The lines under a timeline drive (DESIGN 4.4, 6.6), a row of their own after the drive row, not a slot inside it: a leave and its
/// drive are one spoken element, so a line inside it could not be reached by VoiceOver (R19-11). Each is one line, 16 [13] high:
/// the leg's fuel, always exactly "2.8 gal · $8.67 at $3.098", or "5.5 gal · no price" with Add Price beside it; then the price's source,
/// only where the model names one (the sources differ inside the row's day, or the regional price is still being found), on one line, or
/// in the model's own two lines where the column is narrower ("Libby," / "entered Jun 11"). Nothing with no vehicle or while the drive
/// loads. The drive row itself is the timeline's; the Day pane does not repeat these lines, so no leg's fuel is shown twice.
///
/// Add Price is the host's: it brings the Costs bar into view and focuses its Your price (`CostsBar.priceFocus`).
struct DriveFuelLines: View {
    /// Above and below Add Price's words, inside its button and taken back outside it, so its target is at least 44 [28] high while the line
    /// keeps one line's height (as `TimelineTap`): a footnote line is about 15.5 to 16 pt on iOS, so 15 a side gives 45.5 to 46 (14 gave
    /// 43.5 to 44.0, under the 44 of 4.4 and A1); 13 pt on the Mac, so (28 − 13) / 2 = 7.5, rounded up to 8; growing with the text.
    #if os(macOS)
    static let addPriceReach: CGFloat = 8
    #else
    static let addPriceReach: CGFloat = 15
    #endif

    let value: DriveFuelValue
    let onAddPrice: () -> Void

    @ScaledMetric(relativeTo: .footnote) private var reach = DriveFuelLines.addPriceReach

    init(_ value: DriveFuelValue, onAddPrice: @escaping () -> Void) {
        self.value = value
        self.onAddPrice = onAddPrice
    }

    /// An unpriced leg's row, and only one that has a fuel line: a leg whose price is being found offers none (the model's word).
    var offersAddPrice: Bool { value.fuelLine != nil && value.showsAddPrice }

    /// What VoiceOver reads for the lines: the model's one sentence, its source included; nil with no line.
    var spokenLine: String? { value.fuelLine.map { value.spoken ?? $0 } }

    var body: some View {
        if let fuelLine = value.fuelLine {
            // VoiceOver reads the fuel line as the model's one sentence, its source included ("Fuel 5.5 gallons, no price"), then Add
            // Price as its own button; the source's own text is not read twice.
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: IterSpace.sm) {
                    line(fuelLine).accessibilityLabel(spokenLine ?? fuelLine).iterProbe("drive.fuelLine")
                    if offersAddPrice { addPrice }
                }
                .iterProbe("drive.fuelRow")
                if let source = value.sourceLine {
                    ViewThatFits(in: .horizontal) {
                        line(source).fixedSize()
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(value.sourceLines, id: \.self) { line($0) }
                        }
                    }
                    .accessibilityHidden(true)
                }
            }
            .iterProbe("drive.lines")
        }
    }

    /// Borderless, in the line's own size and the accent's colour, its target reaching past the line by padding it takes back (4.4: a
    /// line under a drive is one line, 16 [13] high).
    private var addPrice: some View {
        Button(action: onAddPrice) {
            Text(CostsWords.addPrice).font(IterFont.footnoteSemibold).foregroundStyle(IterColor.accentText)
                .padding(.horizontal, IterSpace.xs)
                .padding(.vertical, reach)
                .iterFocusRing(cornerRadius: IterRadius.control)
                .contentShape(.rect)
                .iterProbe("drive.addPrice")
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .padding(.horizontal, -IterSpace.xs)
        .padding(.vertical, -reach)
    }

    private func line(_ text: String) -> some View {
        Text(text).font(IterFont.footnote).foregroundStyle(IterText.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

#Preview("Priced, unpriced with Add Price, finding, two sources") {
    VStack(alignment: .leading, spacing: IterSpace.lg) {
        DriveFuelLines(CostsPreviewValues.montana.driveFuel[2], onAddPrice: {})
        DriveFuelLines(CostsPreviewValues.partlyPriced.driveFuel[4], onAddPrice: {})
        DriveFuelLines(CostsPreviewValues.finding.driveFuel[0], onAddPrice: {})
        DriveFuelLines(CostsPreviewValues.mixed.driveFuel[2], onAddPrice: {})
        DriveFuelLines(CostsPreviewValues.mixed.driveFuel[3], onAddPrice: {})
    }
    .padding()
    .frame(width: 260, alignment: .leading)
}
