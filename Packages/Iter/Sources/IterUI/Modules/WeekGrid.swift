import IterModel
import SwiftUI

/// "Light This Week": a row each for sunrise, sunset and night, seven days across, every cell a score on its ramp fill
/// (DESIGN 4.6). The label column is 74 [66] wide, or 26 with symbols only in a narrow panel; seven equal columns; the row
/// pitch is 32 [26] with a 26 [20] pt tile, corner 7; weekday over date above. Selected is a 1.5 pt ink outline; a low-
/// confidence cell is dashed; no forecast is an en dash; loading is a quiet tile. A `Grid`.
public struct WeekGrid: View {
    public struct Column: Identifiable, Hashable, Sendable {
        public var id: Int
        /// "Tue".
        public var weekday: String
        /// "8".
        public var date: String
        /// "Tuesday": for VoiceOver.
        public var longWeekday: String

        public init(id: Int, weekday: String, date: String, longWeekday: String) {
            self.id = id
            self.weekday = weekday
            self.date = date
            self.longWeekday = longWeekday
        }
    }

    public struct Cell: Hashable, Sendable {
        public var score: Int?
        public var isLowConfidence: Bool
        public var isLoading: Bool
        public var confidence: ConfidenceLevel?

        public init(score: Int?, isLowConfidence: Bool = false, isLoading: Bool = false, confidence: ConfidenceLevel? = nil) {
            self.score = score
            self.isLowConfidence = isLowConfidence
            self.isLoading = isLoading
            self.confidence = confidence
        }
    }

    public struct Row: Identifiable, Hashable, Sendable {
        public var id: LightWindowKind { kind }
        public var kind: LightWindowKind
        /// One cell per column.
        public var cells: [Cell]

        public init(kind: LightWindowKind, cells: [Cell]) {
            self.kind = kind
            self.cells = cells
        }
    }

    /// The selected cell: a column and a row.
    public struct Selection: Hashable, Sendable {
        public var column: Int
        public var kind: LightWindowKind
        public init(column: Int, kind: LightWindowKind) {
            self.column = column
            self.kind = kind
        }
    }

    public let columns: [Column]
    public let rows: [Row]
    /// Symbols only in the label column (a narrow panel).
    public var isNarrow: Bool
    @Binding public var selection: Selection?

    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.self) private var env

    // The tile, the cell's narrowest width and the symbol column grow with the text, so no score or weekday is ever cut.
    #if os(macOS)
    @ScaledMetric(relativeTo: .subheadline) private var tileHeight: CGFloat = 20
    @ScaledMetric(relativeTo: .subheadline) private var cellMin: CGFloat = 28
    private static let labelWidth: CGFloat = 66, pitch: CGFloat = 26, tile: CGFloat = 20
    #else
    @ScaledMetric(relativeTo: .subheadline) private var tileHeight: CGFloat = 26
    @ScaledMetric(relativeTo: .subheadline) private var cellMin: CGFloat = 32
    private static let labelWidth: CGFloat = 74, pitch: CGFloat = 32, tile: CGFloat = 26
    #endif
    @ScaledMetric(relativeTo: .footnote) private var narrowLabel: CGFloat = 26
    private static let corner: CGFloat = 7

    public init(columns: [Column], rows: [Row], isNarrow: Bool = false, selection: Binding<Selection?>) {
        self.columns = columns
        self.rows = rows
        self.isNarrow = isNarrow
        self._selection = selection
    }

    /// Symbols only in the label column: a narrow panel, and every accessibility size (the words would not fit 74 pt).
    private var symbolsOnly: Bool { isNarrow || typeSize >= .accessibility1 }
    private var labelColumnWidth: CGFloat { symbolsOnly ? narrowLabel : Self.labelWidth }
    private var rowGap: CGFloat { Self.pitch - Self.tile }

    /// The label column is pinned; the seven columns sit beside it and scroll sideways when they do not fit at the text size.
    public var body: some View {
        HStack(alignment: .top, spacing: 4) {
            labelColumn
            ViewThatFits(in: .horizontal) {
                cells
                ScrollView(.horizontal, showsIndicators: false) { cells.fixedSize(horizontal: true, vertical: false) }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var header: some View {
        VStack(spacing: 0) {
            Text("Wed").font(IterFont.caption).lineLimit(1)
            Text("10").font(IterFont.caption.weight(.semibold).monospacedDigit()).lineLimit(1)
        }
    }

    private var labelColumn: some View {
        VStack(alignment: .leading, spacing: rowGap) {
            header.hidden()                                   // the header row's height, so the labels line up with the tiles
            ForEach(rows) { row in label(row.kind) }
        }
        .frame(width: labelColumnWidth, alignment: .leading)
    }

    private var cells: some View {
        Grid(alignment: .center, horizontalSpacing: 4, verticalSpacing: rowGap) {
            GridRow {
                ForEach(columns) { column in
                    VStack(spacing: 0) {
                        Text(column.weekday).font(IterFont.caption).foregroundStyle(IterText.secondary).lineLimit(1)
                        Text(column.date).font(IterFont.caption.weight(.semibold).monospacedDigit()).foregroundStyle(IterText.primary).lineLimit(1)
                    }
                    .fixedSize()
                    .frame(minWidth: cellMin, maxWidth: .infinity)
                    .accessibilityHidden(true)
                }
            }
            ForEach(rows) { row in
                GridRow {
                    ForEach(Array(row.cells.enumerated()), id: \.offset) { i, cell in
                        if i < columns.count { tile(cell, column: columns[i], kind: row.kind) }
                    }
                }
            }
        }
    }

    private func label(_ kind: LightWindowKind) -> some View {
        HStack(spacing: 6) {
            Image(systemName: LightText.symbol(kind)).font(IterFont.footnote).foregroundStyle(IterText.secondary)
                .frame(width: symbolsOnly ? nil : 18)
            if !symbolsOnly { Text(LightText.name(kind)).font(IterFont.footnote).foregroundStyle(IterText.secondary).lineLimit(1) }
        }
        .frame(height: tileHeight)
        .accessibilityHidden(true)
    }

    @ViewBuilder private func tile(_ cell: Cell, column: Column, kind: LightWindowKind) -> some View {
        let shape = RoundedRectangle(cornerRadius: Self.corner, style: .continuous)
        let selected = selection == Selection(column: column.id, kind: kind)
        let ink = IterColor.resolve("text/primary", in: env)
        let hasScore = cell.score != nil && !cell.isLoading
        let fill = cell.score.map { RampFill(score: $0, in: env) }
        Button { selection = Selection(column: column.id, kind: kind) } label: {
            ZStack {
                if hasScore, let fill { shape.fill(fill.background) } else { shape.fill(IterTone.card) }
                Group {
                    if hasScore, let score = cell.score, let fill {
                        Text(score, format: .number.locale(locale)).foregroundStyle(fill.foreground)
                    } else if cell.isLoading {
                        Text("·").foregroundStyle(IterText.secondary)
                    } else {
                        Text("–").font(IterFont.subheadline.weight(.regular)).foregroundStyle(IterText.secondary)
                    }
                }
                .font(IterFont.subheadline.weight(.bold).monospacedDigit())
                .lineLimit(1)
                outline(shape, selected: selected, lowConfidence: cell.isLowConfidence, ink: ink, hasScore: hasScore, score: cell.score)
            }
            .frame(minWidth: cellMin, maxWidth: .infinity, minHeight: tileHeight, maxHeight: tileHeight)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(cellLabel(cell, column: column, kind: kind))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder private func outline(_ shape: RoundedRectangle, selected: Bool, lowConfidence: Bool, ink: Color, hasScore: Bool, score: Int?) -> some View {
        if selected { shape.strokeBorder(ink, lineWidth: IterStroke.regular) }
        else if lowConfidence { shape.strokeBorder(ink, style: StrokeStyle(lineWidth: IterStroke.thin, dash: [3, 2])) }
        else if env.iterContrast == .increased { shape.strokeBorder(ink, lineWidth: IterStroke.thin) }
        else if !hasScore || (score.map { Double($0) < IterEvent.hairlineBelowScore } ?? true) { shape.strokeBorder(IterTone.separator, lineWidth: IterStroke.hairline) }
        if selected && lowConfidence { shape.inset(by: 2.5).stroke(ink, style: StrokeStyle(lineWidth: IterStroke.thin, dash: [3, 2])) }
    }

    private func cellLabel(_ cell: Cell, column: Column, kind: LightWindowKind) -> String {
        let name = LightText.name(kind).lowercased()
        guard let score = cell.score, !cell.isLoading else {
            let what = cell.isLoading ? String(localized: "loading", bundle: .module, locale: locale, comment: "VoiceOver: a forecast is loading")
                                      : String(localized: "no forecast", bundle: .module, locale: locale, comment: "VoiceOver: no forecast")
            return "\(column.longWeekday), \(name), \(what)"
        }
        let n = score.formatted(.number.locale(locale))
        guard let confidence = cell.confidence else { return "\(column.longWeekday), \(name), \(n)" }
        let c = confidence.name(locale: locale).lowercased()
        return "\(column.longWeekday), \(name), \(n), \(c) \(String(localized: "confidence", bundle: .module, locale: locale, comment: "VoiceOver: word after Low, Medium, High"))"
    }
}
