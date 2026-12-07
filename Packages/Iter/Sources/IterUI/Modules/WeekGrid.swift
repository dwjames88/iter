import IterModel
import SwiftUI

/// "Light This Week": a row each for sunrise, sunset and night, seven days across, every cell a score on its ramp fill
/// (DESIGN 4.6). The tile is 26 [20] pt, corner 7; weekday over date above. Selected is a 1.5 pt ink outline; a low-confidence cell
/// is dashed; no forecast is an en dash; loading is a quiet tile.
///
/// **Every cell is a button with a hit area of at least 44 × 44 pt on iOS and 28 × 28 on the Mac** (`IterSize.hitTargetPlatform`);
/// the tile keeps its visual size, centred in it. (DESIGN.md's checklist item 37 chose 32 × 26 cells on iOS and the Mac; the
/// full-size targets replace that choice.) Seven columns of 44 do not fit beside a label column on any phone, so there are three
/// layouts, tried in this order:
///
/// 1. **Columns**: a label column (74 [66] pt, or 26 with symbols only in a narrow panel) beside seven equal columns. Where it fits:
///    the Mac, the iPad, and a phone held wide.
/// 2. **Stacked**: each row's label (symbol and name) on its own line above its row of seven cells, which then span the whole
///    width (44.4 pt each in a 375 pt phone's module). The phones.
/// 3. **Scrolling**: a pinned symbols-only label column and a row of cells that scrolls sideways. From `accessibility1`, or when
///    the text is too large for the others.
///
/// VoiceOver reads it as a table: the grid says how many rows and columns it has, each row is a group named for its window, and
/// each cell reads "Wednesday, sunset, 78, medium confidence" (column header, row header, value).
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
    @ScaledMetric(relativeTo: .subheadline) private var tileHeight: CGFloat = 20
    private static let labelWidth: CGFloat = 66
    #else
    @ScaledMetric(relativeTo: .subheadline) private var tileHeight: CGFloat = 26
    private static let labelWidth: CGFloat = 74
    #endif
    @ScaledMetric(relativeTo: .footnote) private var narrowLabel: CGFloat = 26
    @ScaledMetric(relativeTo: .footnote) private var labelLineHeight: CGFloat = 20
    private static let corner: CGFloat = 7
    private static let columnGap: CGFloat = 4

    public init(columns: [Column], rows: [Row], isNarrow: Bool = false, title: String? = nil, selection: Binding<Selection?>) {
        self.columns = columns
        self.rows = rows
        self.isNarrow = isNarrow
        self.title = title
        self._selection = selection
    }

    /// The smallest hit area of a cell: 44 pt on iOS, 28 on the Mac.
    public static var minimumHitSize: CGFloat { IterSize.hitTargetPlatform }

    /// A row's height: the hit area, or the tile if the text has made it taller.
    private var rowHeight: CGFloat { max(Self.minimumHitSize, tileHeight) }

    private static let scoreToken = TypographyToken("week/score", .subheadline, .bold, .standard, monoDigits: true, mac: .init(.subheadline, .bold), "A cell's score.")

    private var hundredWidth: CGFloat { ceil(FontMeasure.width("100", token: Self.scoreToken, dynamicTypeSize: typeSize)) }

    /// The narrowest a cell may be: its hit area, or what "100" needs at this text size with 2 pt each side inside the tile and 2 pt
    /// between tiles.
    private var cellMin: CGFloat { max(Self.minimumHitSize, hundredWidth + 8) }

    /// The tile's widest: 48 pt, so on a phone the tile fills its cell less 4 pt and the first and last tiles are flush with the label and the
    /// module's padding; or what "100" needs at this text size with 5 pt each side.
    private var tileMaxWidth: CGFloat { max(48, hundredWidth + 10) }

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
        HStack(alignment: .top, spacing: Self.columnGap) {
            VStack(alignment: .leading, spacing: 0) {
                header.hidden()
                ForEach(rows) { row in label(row.kind, showName: !symbolsOnly).frame(height: rowHeight) }
            }
            .frame(width: labelColumnWidth, alignment: .leading)
            cells(equalWidth: true).padding(.trailing, -Self.columnGap / 2)
        }
    }

    /// 2. Each label on its own line above its row of cells, which span the whole width.
    private var stacked: some View {
        VStack(alignment: .leading, spacing: 0) {
            // The cells' hit areas reach 2 pt past the content edge on each side, so the first and last tiles are flush with the
            // label and with the module's padding, and a 375 pt phone's 311 pt are seven cells of 44.9.
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 0) { ForEach(columns) { headerCell($0, fixedWidth: nil) } }
                ForEach(rows) { row in
                    label(row.kind, showName: true).frame(height: labelLineHeight).padding(.top, 4)
                        .padding(.leading, Self.columnGap / 2)
                    tileRow(row, fixedWidth: nil)
                }
            }
            .padding(.horizontal, -Self.columnGap / 2)
        }
    }

    /// 3. A pinned label column of symbols and a row of cells that scrolls sideways.
    private var scrolling: some View {
        HStack(alignment: .top, spacing: Self.columnGap) {
            VStack(alignment: .leading, spacing: 0) {
                header.hidden()
                ForEach(rows) { row in label(row.kind, showName: false).frame(height: rowHeight) }
            }
            .frame(width: narrowLabel, alignment: .leading)
            ScrollView(.horizontal, showsIndicators: false) { cells(equalWidth: false).fixedSize(horizontal: true, vertical: false) }
        }
    }

    private func cells(equalWidth: Bool) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) { ForEach(columns) { headerCell($0, fixedWidth: equalWidth ? nil : cellMin) } }
            ForEach(rows) { row in tileRow(row, fixedWidth: equalWidth ? nil : cellMin) }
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

    private func tileRow(_ row: Row, fixedWidth: CGFloat?) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(row.cells.enumerated()), id: \.offset) { i, cell in
                if i < columns.count { cellButton(cell, column: columns[i], kind: row.kind, fixedWidth: fixedWidth) }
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

    /// A cell: a button whose hit area is the whole cell (`minimumHitSize` high, at least as wide), the tile centred in it.
    private func cellButton(_ cell: Cell, column: Column, kind: LightWindowKind, fixedWidth: CGFloat?) -> some View {
        let shape = RoundedRectangle(cornerRadius: Self.corner, style: .continuous)
        let selected = selection == Selection(column: column.id, kind: kind)
        return Button { selection = Selection(column: column.id, kind: kind) } label: {
            tile(cell, shape: shape, selected: selected)
                .frame(maxWidth: tileMaxWidth, minHeight: tileHeight, maxHeight: tileHeight)
                .iterFocusRing(cornerRadius: Self.corner)
                .padding(.horizontal, Self.columnGap / 2)
                .frame(width: fixedWidth, height: rowHeight)
                .frame(minWidth: fixedWidth == nil ? cellMin : nil, maxWidth: fixedWidth == nil ? .infinity : nil, minHeight: rowHeight)
                .overlay { if showsHitAreas { Rectangle().strokeBorder(Color(red: 0.85, green: 0, blue: 0.55).opacity(0.8), lineWidth: 1) } }
                .contentShape(Rectangle())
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
