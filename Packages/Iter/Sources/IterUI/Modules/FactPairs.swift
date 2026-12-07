import SwiftUI

/// Labelled values on aligned columns (DESIGN 4.6): a `caption` label over a `subheadline` semibold tabular value
/// [10 over 11 on the Mac]. Columns are equal. At least 37 [28] high. From `accessibility1` the pairs stack as rows, the
/// label leading and the value trailing. Used wherever a plain run of dot-joined facts would otherwise stand: the trip
/// header, the day title, the Next Trip card, the Go tray, the Results foot, the Sky module in Go.
public struct FactPairs: View {
    public struct Fact: Identifiable, Hashable, Sendable {
        public var id: String { label }
        public var label: String
        public var value: String

        public init(_ label: String, _ value: String) {
            self.label = label
            self.value = value
        }
    }

    public let facts: [Fact]
    /// How many columns a row has; more facts wrap onto further rows. nil puts every fact in one row.
    public var columns: Int?
    /// The value's colour: primary by default.
    public var valueStyle: AnyShapeStyle

    @Environment(\.dynamicTypeSize) private var typeSize

    public init(_ facts: [Fact], columns: Int? = nil, valueStyle: AnyShapeStyle = AnyShapeStyle(IterText.primary)) {
        self.facts = facts
        self.columns = columns
        self.valueStyle = valueStyle
    }

    private var minHeight: CGFloat {
        #if os(macOS)
        28
        #else
        37
        #endif
    }

    public var body: some View {
        Group {
            if typeSize >= .accessibility1 { stacked } else { grid }
        }
        .accessibilityElement(children: .contain)
    }

    private var rows: [[Fact]] {
        let n = max(columns ?? facts.count, 1)
        return stride(from: 0, to: facts.count, by: n).map { Array(facts[$0..<min($0 + n, facts.count)]) }
    }

    private var grid: some View {
        let n = max(columns ?? facts.count, 1)
        return Grid(alignment: .topLeading, horizontalSpacing: 8, verticalSpacing: 8) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                GridRow {
                    ForEach(row) { cell($0) }
                    // A short last row keeps its columns the width of the others.
                    ForEach(0..<(n - row.count), id: \.self) { _ in Color.clear.gridCellUnsizedAxes([.horizontal, .vertical]) }
                }
            }
        }
    }

    private func cell(_ fact: Fact) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(fact.label).font(IterFont.caption).foregroundStyle(IterText.secondary).lineLimit(1)
            Text(fact.value).font(IterFont.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(valueStyle)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(fact.label), \(fact.value)")
    }

    private var stacked: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(facts) { fact in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(fact.label).font(IterFont.caption).foregroundStyle(IterText.secondary)
                    Spacer(minLength: 8)
                    Text(fact.value).font(IterFont.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(valueStyle)
                        .multilineTextAlignment(.trailing)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(fact.label), \(fact.value)")
            }
        }
    }
}
