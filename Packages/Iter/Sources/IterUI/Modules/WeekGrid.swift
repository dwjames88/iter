import IterModel
import SwiftUI

/// "Light This Week": a row each for sunrise, sunset and night, seven days across, every cell a score on its ramp fill (DESIGN 4.6).
///
/// **Stacked (iPhone, iPad sidebar).** The weekday over the date above seven equal columns (48.3 pt each on a 402 pt phone, 44.4 on a
/// 375). Per window: a label line 18 high (the symbol and the word in `footnote`), 4 pt, then a row of tiles 28 high and the column's
/// width less 4, corner 8, the score in `subheadline` bold; 12 pt before the next window's label, so each label reads with the row it
/// names. **Every cell is a button whose target is its whole column wide and 44 pt tall, centred on its tile**; the targets run into the
/// label line above, which is not interactive, and never into each other.
///
/// **Label column (Mac, and any panel wide enough for it).** An 88 pt label column, so "Golden hour" fits (26 with the symbols alone in a narrow panel) beside
/// the seven columns; row pitch 28 on the Mac with a 22 pt tile, 44 on iOS with the 28 pt tile.
///
/// The layouts are tried in this order: the label column, the stacked form, then a pinned symbols-only label column and a row of cells
/// that scrolls sideways (from `accessibility1`, or when the text is too large for the others). Put the grid in a `ModuleCard` with
/// `minContentWidth: WeekGrid.minimumStackedWidth` so the module's side padding gives way before a column goes under 44.
///
/// VoiceOver reads a table: the grid says how many rows and columns it has, each row is a group named for its window, and each cell
/// reads "Wednesday, sunset, 78, medium confidence" (column header, row header, value).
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
    /// The grid's title for VoiceOver ("Light this week"), spoken before its size.
    public var title: String?
    @Binding public var selection: Selection?

    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.iterShowsHitAreas) private var showsHitAreas
    @Environment(\.self) private var env

    // Sizes that grow with the text, so no score or weekday is ever cut.
    #if os(macOS)
    @ScaledMetric(relativeTo: .subheadline) private var tileHeight: CGFloat = 22
    private static let labelWidth: CGFloat = 88, columnsRowPitch: CGFloat = 28, corner: CGFloat = 7
    #else
    @ScaledMetric(relativeTo: .subheadline) private var tileHeight: CGFloat = 28
    private static let labelWidth: CGFloat = 98, columnsRowPitch: CGFloat = 44, corner: CGFloat = 8
    #endif
    @ScaledMetric(relativeTo: .footnote) private var narrowLabel: CGFloat = 26
    @ScaledMetric(relativeTo: .footnote) private var labelLine: CGFloat = 18
    /// The tile is its column less 4: 2 pt each side.
    private static let tileInset: CGFloat = 2
    /// 4 pt between a window's label and its tiles; 12 between a row's tiles and the next label; 6 under the weekday header.
    private static let labelToTiles: CGFloat = 4, rowToLabel: CGFloat = 12, headerToFirst: CGFloat = 6

    public init(columns: [Column], rows: [Row], isNarrow: Bool = false, title: String? = nil, selection: Binding<Selection?>) {
        self.columns = columns
        self.rows = rows
        self.isNarrow = isNarrow
        self.title = title
        self._selection = selection
    }

    /// The smallest hit area of a cell: 44 pt on iOS, 28 on the Mac.
    public static var minimumHitSize: CGFloat { IterSize.hitTargetPlatform }

    /// The width of seven columns at the smallest hit width: what the module around a stacked grid must keep (308 on iOS).
    public static var minimumStackedWidth: CGFloat { 7 * minimumHitSize }

    /// A cell's hit area: its column wide and at least `minimumHitSize` tall, centred on its tile.
    static func hitRect(tile cell: CGRect) -> CGRect {
        let h = max(cell.height, minimumHitSize)
        return CGRect(x: cell.minX, y: cell.midY - h / 2, width: cell.width, height: h)
    }

    private struct HitShape: Shape {
        func path(in rect: CGRect) -> Path { Path(WeekGrid.hitRect(tile: rect)) }
    }

    private var hundredWidth: CGFloat {
        ceil(FontMeasure.width("100", token: Self.scoreToken, dynamicTypeSize: typeSize))
    }

    private static let scoreToken = TypographyToken("week/score", .subheadline, .bold, .standard, monoDigits: true, mac: .init(.subheadline, .bold), "A cell's score.")

    /// A cell's narrowest width: its hit width, or what "100" needs at this text size with 2 pt each side of the score in the tile, and the
    /// tile's own 2 pt each side in the cell. A narrow panel keeps the tile's 2 and takes the score's out (4 in all), so the symbol column
    /// and seven columns fit the docked card's 232 pt (26 + 4 + 7 × 28); from `accessibility1` the grid scrolls and keeps the 8.
    private var cellMin: CGFloat { max(Self.minimumHitSize, hundredWidth + (isNarrow && typeSize < .accessibility1 ? 4 : 8)) }

    private var symbolsOnly: Bool { isNarrow || typeSize >= .accessibility1 }
    private var labelColumnWidth: CGFloat { symbolsOnly ? narrowLabel : Self.labelWidth }

    public var body: some View {
        Group {
            if typeSize >= .accessibility1 {
                scrolling
            } else {
                ViewThatFits(in: .horizontal) {
                    columnsLayout
                    stacked
                    scrolling
                }
            }
        }
        .accessibilityRepresentation { table }
    }

    // MARK: Layouts

    /// 1. A label column beside seven equal columns.
    private var columnsLayout: some View {
        HStack(alignment: .top, spacing: 4) {
            VStack(alignment: .leading, spacing: 0) {
                header.hidden()
                ForEach(rows) { row in label(row.kind, showName: !symbolsOnly).frame(height: Self.columnsRowPitch) }
            }
            .frame(width: labelColumnWidth, alignment: .leading)
            VStack(spacing: 0) {
                HStack(spacing: 0) { ForEach(columns) { headerCell($0, fixedWidth: nil) } }
                ForEach(Array(rows.enumerated()), id: \.element.id) { r, row in tileRow(row, rowIndex: r, fixedWidth: nil).frame(height: Self.columnsRowPitch) }
            }
        }
        .iterProbe("week.grid")
    }

    /// 2. Each window's label on its own line, 4 pt above its tiles and 12 below the row before it; the cells span the whole width.
    private var stacked: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) { ForEach(columns) { headerCell($0, fixedWidth: nil) } }.iterProbe("week.header")
            ForEach(Array(rows.enumerated()), id: \.element.id) { r, row in
                // A narrow panel labels its rows with symbols alone (DESIGN 2.4), here as in the label column.
                label(row.kind, showName: !symbolsOnly)
                    .frame(height: labelLine)
                    .iterProbe("week.label.\(r)")
                    .padding(.leading, Self.tileInset)
                    .padding(.top, r == 0 ? Self.headerToFirst : Self.rowToLabel)
                    .padding(.bottom, Self.labelToTiles)
                tileRow(row, rowIndex: r, fixedWidth: nil)
            }
        }
        .iterProbe("week.grid")
    }

    /// 3. A pinned label column of symbols and a row of cells that scrolls sideways.
    private var scrolling: some View {
        HStack(alignment: .top, spacing: 4) {
            VStack(alignment: .leading, spacing: 0) {
                header.hidden()
                ForEach(rows) { row in label(row.kind, showName: false).frame(height: max(Self.minimumHitSize, tileHeight)) }
            }
            .frame(width: narrowLabel, alignment: .leading)
            ScrollView(.horizontal, showsIndicators: false) {
                VStack(spacing: 0) {
                    HStack(spacing: 0) { ForEach(columns) { headerCell($0, fixedWidth: cellMin) } }
                    ForEach(Array(rows.enumerated()), id: \.element.id) { r, row in
                        tileRow(row, rowIndex: r, fixedWidth: cellMin).frame(height: max(Self.minimumHitSize, tileHeight))
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
            }
        }
    }

    // MARK: Pieces

    /// A header's height, drawn (hidden) in the label column so the labels line up with the rows.
    private var header: some View {
        VStack(spacing: 0) {
            Text("Wed").font(IterFont.caption).lineLimit(1)
            Text("10").font(IterFont.caption.weight(.semibold).monospacedDigit()).lineLimit(1)
        }
    }

    private func headerCell(_ column: Column, fixedWidth: CGFloat?) -> some View {
        VStack(spacing: 0) {
            Text(column.weekday).font(IterFont.caption).foregroundStyle(IterText.secondary).lineLimit(1)
            Text(column.date).font(IterFont.caption.weight(.semibold).monospacedDigit()).foregroundStyle(IterText.primary).lineLimit(1)
        }
        .fixedSize()
        .frame(width: fixedWidth, alignment: .center)
        .frame(minWidth: fixedWidth == nil ? cellMin : nil, maxWidth: fixedWidth == nil ? .infinity : nil)
        .accessibilityHidden(true)
    }

    private func tileRow(_ row: Row, rowIndex: Int, fixedWidth: CGFloat?) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(row.cells.enumerated()), id: \.offset) { i, cell in
                if i < columns.count { cellButton(cell, column: columns[i], kind: row.kind, fixedWidth: fixedWidth, name: "week.tile.\(rowIndex).\(i)") }
            }
        }
    }

    private func label(_ kind: LightWindowKind, showName: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: LightText.symbol(kind)).font(IterFont.footnote).foregroundStyle(IterText.secondary)
                .frame(width: showName ? 18 : nil)
            if showName { Text(LightText.name(kind)).font(IterFont.footnote).foregroundStyle(IterText.secondary).lineLimit(1) }
        }
        .accessibilityHidden(true)
    }

    /// A cell: a button whose hit area is its whole column and at least `minimumHitSize` tall, centred on the tile. The tile is
    /// the column less 4 and 28 [22] high; the hit area reaches 8 pt above and below it on iOS, into the label line above (which is not
    /// interactive) and the gap below, never into the next row's.
    private func cellButton(_ cell: Cell, column: Column, kind: LightWindowKind, fixedWidth: CGFloat?, name: String) -> some View {
        let shape = RoundedRectangle(cornerRadius: Self.corner, style: .continuous)
        let selected = selection == Selection(column: column.id, kind: kind)
        return Button { selection = Selection(column: column.id, kind: kind) } label: {
            tile(cell, shape: shape, selected: selected)
                .frame(maxWidth: .infinity, minHeight: tileHeight, maxHeight: tileHeight)
                .iterFocusRing(cornerRadius: Self.corner)
                .padding(.horizontal, Self.tileInset)
                .iterProbe(name)
                .frame(width: fixedWidth, height: tileHeight)
                .frame(minWidth: fixedWidth == nil ? cellMin : nil, maxWidth: fixedWidth == nil ? .infinity : nil)
                .overlay { if showsHitAreas { HitShape().stroke(Color(red: 0.85, green: 0, blue: 0.55).opacity(0.8), lineWidth: 1) } }
                .contentShape(HitShape())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .accessibilityLabel(cellLabel(cell, column: column, kind: kind))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder private func tile(_ cell: Cell, shape: RoundedRectangle, selected: Bool) -> some View {
        let ink = IterColor.resolve("text/primary", in: env)
        let hasScore = cell.score != nil && !cell.isLoading
        let fill = cell.score.map { RampFill(score: $0, in: env) }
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
            .fixedSize()
            outline(shape, selected: selected, lowConfidence: cell.isLowConfidence, ink: ink, hasScore: hasScore, score: cell.score)
        }
    }

    @ViewBuilder private func outline(_ shape: RoundedRectangle, selected: Bool, lowConfidence: Bool, ink: Color, hasScore: Bool, score: Int?) -> some View {
        if selected { shape.strokeBorder(ink, lineWidth: IterStroke.regular) }
        else if lowConfidence { shape.strokeBorder(ink, style: StrokeStyle(lineWidth: IterStroke.thin, dash: [3, 2])) }
        else if env.iterContrast == .increased { shape.strokeBorder(ink, lineWidth: IterStroke.thin) }
        else if !hasScore || (score.map { Double($0) < IterEvent.hairlineBelowScore } ?? true) { shape.strokeBorder(IterTone.separator, lineWidth: IterStroke.hairline) }
        if selected && lowConfidence { shape.inset(by: 2.5).stroke(ink, style: StrokeStyle(lineWidth: IterStroke.thin, dash: [3, 2])) }
    }

    // MARK: VoiceOver: a table

    /// "Light this week, table with 3 rows and 7 columns".
    var tableLabel: String {
        let r = rows.count.formatted(.number.locale(locale)), c = columns.count.formatted(.number.locale(locale))
        let size = String(localized: "table with \(r) rows and \(c) columns", bundle: .module, locale: locale,
                          comment: "VoiceOver: the week grid is a table; its size")
        return title.map { "\($0), \(size)" } ?? size
    }

    /// "Sunset, row 2 of 3": the row header, and where the row is.
    func rowLabel(_ index: Int, _ row: Row) -> String {
        let n = (index + 1).formatted(.number.locale(locale)), of = rows.count.formatted(.number.locale(locale))
        return String(localized: "\(LightText.name(row.kind)), row \(n) of \(of)", bundle: .module, locale: locale,
                      comment: "VoiceOver: a row of the week grid: its window, its place")
    }

    /// What VoiceOver walks, in place of the drawn cells: the table, its rows as groups, their cells as buttons.
    private var table: some View {
        VStack {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                VStack {
                    ForEach(Array(row.cells.enumerated()), id: \.offset) { i, cell in
                        if i < columns.count {
                            let column = columns[i]
                            let selected = selection == Selection(column: column.id, kind: row.kind)
                            Button(cellLabel(cell, column: column, kind: row.kind)) { selection = Selection(column: column.id, kind: row.kind) }
                                .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
                        }
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(rowLabel(index, row))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tableLabel)
    }

    /// "Wednesday, sunset, 78, medium confidence": the column header, the row header, then the value.
    func cellLabel(_ cell: Cell, column: Column, kind: LightWindowKind) -> String {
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
