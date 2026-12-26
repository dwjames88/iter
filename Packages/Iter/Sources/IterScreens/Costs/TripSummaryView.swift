import IterFeatures
import IterModel
import IterUI
import SwiftUI

/// Summary (DESIGN 2.12; frames 16 and 17): the trip's figures on one level, each beside the figures it is made of. Vehicle and Price,
/// the inputs; Days, the Day panes stacked (one tap selects that day on the trip) and a totals row; By Leg, closed, a table of the legs
/// and their totals; Lodging, one row per stay and their total; the foot. An empty trip keeps Vehicle and Price only. Every figure and
/// word is the model's; the times and durations are put into words here (`CostsFormat`).
///
/// The content of a pushed level: the host gives the navigation bar ("Summary", Back), the scroll view and the panel's margin.
struct TripSummaryView: View {
    enum Part: CaseIterable { case vehicleAndPrice, days, byLeg, lodging, foot }

    /// The overview's Fuel box, for the page to scroll to when a day's Add Price asks for it.
    static let priceAnchor = "trip.overview.price"

    /// Summary is a pushed level (`.level`); the Mac's trip overview is the same figures as the trip's own page (`.overview`): the totals first, each day a row that opens it, then the
    /// vehicle and price, the lodging, By Leg and, closed, About These Figures, which holds the foot (DESIGN 1.4, REVIEW-12 section C).
    enum Style { case level, overview }

    let values: SummaryCostValues
    /// The schedule's facts of each day: a day's pane needs them beside its costs.
    let schedule: [DayScheduleFacts]
    let deviceZone: TimeZone
    let today: LocalDay
    let onChooseVehicle: () -> Void
    let onSetBasis: (FuelBasis, String?) -> PriceEntryResult
    let onCommitPrice: (String) -> PriceEntryResult
    let onUseAverages: () -> Void
    var onUseLastPrice: (() -> PriceEntryResult)?
    let onSelectDay: (Int) -> Void
    /// An unpriced stay's Add Price: the host opens that stop's Stay module with its Total field focused.
    let onAddLodgingPrice: (UUID) -> Void
    var style: Style = .level
    /// The overview's Totals box: Fuel is a dash because a price is missing, so its caption is Add Price, which the page answers by showing Vehicle and Price (nil: no caption).
    var onAddFuelPrice: (() -> Void)?
    /// The overview's Vehicle row opens a pop-up on the card rather than a page (REVIEW-12 question 3): whether it shows, and what it holds. nil: the row calls `onChooseVehicle`.
    var choosingVehicle: Binding<Bool>?
    var vehiclePopover: AnyView?

    @Environment(\.locale) private var locale
    @State private var byLegOpen: Bool
    /// The overview's About These Figures, closed until opened.
    @State private var figuresOpen: Bool
    #if os(macOS)
    @FocusState private var focusedDay: Int?
    #endif

    /// `byLegOpen` is for the reference that shows By Leg open; it opens closed everywhere else (2.12). `figuresOpen` is the same for the overview's About These Figures, for a test.
    init(_ values: SummaryCostValues, schedule: [DayScheduleFacts], deviceZone: TimeZone, today: LocalDay, onChooseVehicle: @escaping () -> Void,
         onSetBasis: @escaping (FuelBasis, String?) -> PriceEntryResult, onCommitPrice: @escaping (String) -> PriceEntryResult,
         onUseAverages: @escaping () -> Void, onUseLastPrice: (() -> PriceEntryResult)? = nil, onSelectDay: @escaping (Int) -> Void,
         onAddLodgingPrice: @escaping (UUID) -> Void, byLegOpen: Bool = false, figuresOpen: Bool = false, style: Style = .level,
         onAddFuelPrice: (() -> Void)? = nil, choosingVehicle: Binding<Bool>? = nil, vehiclePopover: AnyView? = nil) {
        self.values = values
        self.schedule = schedule
        self.deviceZone = deviceZone
        self.today = today
        self.onChooseVehicle = onChooseVehicle
        self.onSetBasis = onSetBasis
        self.onCommitPrice = onCommitPrice
        self.onUseAverages = onUseAverages
        self.onUseLastPrice = onUseLastPrice
        self.onSelectDay = onSelectDay
        self.onAddLodgingPrice = onAddLodgingPrice
        self.style = style
        self.onAddFuelPrice = onAddFuelPrice
        self.choosingVehicle = choosingVehicle
        self.vehiclePopover = vehiclePopover
        _byLegOpen = State(initialValue: byLegOpen)
        _figuresOpen = State(initialValue: figuresOpen)
    }

    var body: some View {
        if style == .overview { overviewBody } else { levelBody }
    }

    private var levelBody: some View {
        VStack(alignment: .leading, spacing: IterSpace.lg) {
            ForEach(parts, id: \.self) { part in
                switch part {
                case .vehicleAndPrice: titled(part) { IterUI.ModuleCard { vehicleAndPrice } }
                case .days: titled(part) { days }
                case .byLeg: byLeg
                case .lodging: titled(part) { IterUI.ModuleCard { lodging } }
                case .foot: foot
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: The overview (the Mac's trip page)

    private var overviewBody: some View {
        VStack(alignment: .leading, spacing: IterSpace.lg) {
            if !values.days.isEmpty {
                IterUI.ModuleCard { totalsPairs }   // no title over it: its pairs say what they are
                titled(.days) { overviewDays }
            }
            titled(.vehicleAndPrice) { IterUI.ModuleCard { vehicleAndPrice } }
                .popover(isPresented: choosingVehicle ?? .constant(false), arrowEdge: .bottom) { if let vehiclePopover { vehiclePopover } }
                .id(Self.priceAnchor)
            if !values.days.isEmpty, !values.lodging.isEmpty { titled(.lodging) { IterUI.ModuleCard { lodging } } }
            if !values.days.isEmpty, !values.legs.isEmpty { byLeg }
            if !values.days.isEmpty, !values.foot.isEmpty { aboutTheseFigures }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The whole trip's figures as pairs: Distance, Driving, Fuel, Lodging, Total (the sums of the days below them).
    var totalsFacts: [FactPairs.Fact] {
        let t = values.totals
        // The dash under Fuel says why and offers the way out: Add Price (the page, which knows a price is missing and not merely being found, gives the closure).
        let fuelNeedsPrice = t.fuel == StatRow.unknown && onAddFuelPrice != nil
        let facts: [FactPairs.Fact] = [
            FactPairs.Fact(CostsWords.distance, t.distance), FactPairs.Fact(CostsWords.driving, t.driving),
            FactPairs.Fact(CostsWords.fuel, t.fuel, caption: fuelNeedsPrice ? CostsWords.addPrice : nil, captionIsAction: fuelNeedsPrice),
            FactPairs.Fact(CostsWords.lodging, t.lodging ?? StatRow.unknown), FactPairs.Fact(CostsWords.total, t.total ?? StatRow.unknown, caption: t.totalCaption),
        ]
        return facts
    }

    /// The totals as the overview draws them: a cost that is not known is left out rather than drawn as a dash, and Fuel, where a missing price is why, reads "No price" over its Add Price.
    /// Distance and Driving are always there (a dash in them is a drive still being worked out).
    var drawnTotals: [FactPairs.Fact] {
        totalsFacts.compactMap { fact in
            guard fact.value == StatRow.unknown, ![CostsWords.distance, CostsWords.driving].contains(fact.label) else { return fact }
            guard fact.captionIsAction else { return nil }
            var unpriced = fact
            unpriced.value = CostsWords.noPriceValue
            return unpriced
        }
    }

    private var totalsPairs: some View {
        FactPairs(drawnTotals, columns: 3, onCaption: { id in if id == CostsWords.fuel { onAddFuelPrice?() } }).iterProbe("overview.totals")
    }

    /// Each day as a row that opens it, with a hairline between; the day panes' own figures, none of their eight pairs.
    private var overviewDays: some View {
        VStack(spacing: 0) {
            ForEach(panes, id: \.costs.dayIndex) { pane in
                OverviewDayRow(values: pane.values(locale: locale), select: pane.onSelectDay ?? {})
                Divider()
            }
        }
    }

    // MARK: What a test reads

    /// 2.12 States: "An empty trip: Vehicle and Price only". A section with nothing in it is not drawn.
    var parts: [Part] {
        guard !values.days.isEmpty else { return [.vehicleAndPrice] }
        return Part.allCases.filter { part in
            switch part {
            case .byLeg: !values.legs.isEmpty
            case .lodging: !values.lodging.isEmpty
            case .foot: !values.foot.isEmpty
            case .vehicleAndPrice, .days: true
            }
        }
    }

    /// A part's title over it; the foot has none (2.12; frames 16 and 17).
    static func sectionTitle(_ part: Part) -> String? {
        switch part {
        case .vehicleAndPrice: CostsWords.vehicleAndPriceSection
        case .days: CostsWords.daysSection
        case .byLeg: CostsWords.byLegSection
        case .lodging: CostsWords.lodging
        case .foot: nil
        }
    }

    /// The foot's lines as drawn: the formula, then the credits, the model's (2.12, R13-8).
    var footLines: [String] { values.foot }

    var vehicleAndPrice: SummaryVehicleAndPrice {
        SummaryVehicleAndPrice(values: values, onChooseVehicle: { if let choosingVehicle { choosingVehicle.wrappedValue = true } else { onChooseVehicle() } }, onSetBasis: onSetBasis, onCommitPrice: onCommitPrice,
                               onUseAverages: onUseAverages, onUseLastPrice: onUseLastPrice, evenEdges: style == .overview)
    }

    var lodging: SummaryLodging {
        SummaryLodging(values.lodging, total: values.lodgingTotal, totalSpoken: values.lodgingTotalSpoken, oneRow: style == .overview, onAddPrice: onAddLodgingPrice)
    }

    /// Each day's pane, in the trip's order, as Summary's: one button that selects the day. The host gives facts for every day: a day
    /// without them would be counted in the totals row and missing above it.
    var panes: [DayPane] {
        assert(values.days.allSatisfy { day in schedule.contains { $0.dayIndex == day.dayIndex } }, "every day of Summary needs its facts")
        return values.days.compactMap { day in
            schedule.first { $0.dayIndex == day.dayIndex }.map { facts in
                DayPane(facts, day, deviceZone: deviceZone, today: today, onSelectDay: { onSelectDay(day.dayIndex) })
            }
        }
    }

    /// Distance, Driving, Fuel, Lodging, Total of the whole trip, the sums of the panes above it (R11-3): one row named Trip. Driving is the
    /// model's sum, hours and minutes at any size (R13-1). On a phone Driving drops first, then Lodging (4.6).
    var daysTotals: StatTable {
        let total = values.totals
        let cells = [CostsWords.tripTotalsRow, total.distance, total.driving, total.fuel,
                     total.lodging ?? StatRow.unknown, total.total ?? StatRow.unknown]
        // With no vehicle the trip's Total is its Lodging and says so, "lodging only" under it, as the model gives it.
        return StatTable(columns: Self.daysColumns, rows: [],
                         totals: StatRow(cells: cells, caption: [nil, nil, nil, nil, nil, total.totalCaption], spoken: total.spoken))
    }

    /// Leg, Distance, Drive, Fuel with its gallons and price, each leg in trip order, and the totals row that adds them; Drive drops first.
    func byLegTable(locale: Locale) -> StatTable {
        let rows = values.legs.map { leg in
            StatRow(cells: [leg.title, leg.distance, CostsFormat.duration(minutes: leg.driveMinutes, locale: locale), leg.fuel],
                    caption: [nil, nil, nil, leg.fuelCaption], spoken: leg.spoken)
        }
        let total = values.legTotals
        return StatTable(columns: Self.byLegColumns, rows: rows,
                         totals: StatRow(cells: [CostsWords.total, total.distance,
                                                 total.driving, total.fuel],
                                         caption: [nil, nil, nil, total.fuelCaption], spoken: total.spoken))
    }

    /// The Day pane ↑ or ↓ moves to on the Mac: the one before or after, staying put at either end.
    static func day(from current: Int?, by step: Int, in days: [Int]) -> Int? {
        guard let current, let at = days.firstIndex(of: current) else { return current }
        return days[min(max(at + step, 0), days.count - 1)]
    }

    static let daysColumns = [StatColumn(title: ""), StatColumn(title: CostsWords.distance), StatColumn(title: CostsWords.driving, dropOrder: 0),
                              StatColumn(title: CostsWords.fuel), StatColumn(title: CostsWords.lodging, dropOrder: 1),
                              StatColumn(title: CostsWords.total)]
    static let byLegColumns = [StatColumn(title: CostsWords.legColumn), StatColumn(title: CostsWords.distance),
                               StatColumn(title: CostsWords.drive, dropOrder: 0), StatColumn(title: CostsWords.fuel)]

    // MARK: Sections

    private var days: some View {
        VStack(alignment: .leading, spacing: IterSpace.md) {
            ForEach(panes, id: \.costs.dayIndex) { pane in
                #if os(macOS)
                pane.focused($focusedDay, equals: pane.costs.dayIndex)
                #else
                pane
                #endif
            }
            daysTotals.padding(.top, IterSpace.sm)
        }
        #if os(macOS)
        .onMoveCommand { direction in
            let step = direction == .up ? -1 : direction == .down ? 1 : 0
            focusedDay = Self.day(from: focusedDay, by: step, in: values.days.map(\.dayIndex))
        }
        #endif
    }

    /// The system's disclosure, closed (2.12). Its whole row opens it, a target of 44 [28]: iOS's label toggles by itself; on the Mac only
    /// the triangle would, so the label is a plain button that toggles it too.
    private var byLeg: some View {
        DisclosureGroup(isExpanded: $byLegOpen) {
            byLegTable(locale: locale).padding(.top, IterSpace.sm)
                .padding(.horizontal, style == .overview ? IterModuleMetrics.padding : 0)   // on the edges of the boxes' contents, under its own title
        } label: {
            #if os(macOS)
            Button { byLegOpen.toggle() } label: { byLegLabel.iterFocusRing(cornerRadius: IterRadius.control).contentShape(.rect) }
                .buttonStyle(.plain)
                .focusEffectDisabled()
            #else
            byLegLabel
            #endif
        }
        .iterProbe("summary.byLeg")
    }

    private var byLegLabel: some View {
        HStack(alignment: .firstTextBaseline, spacing: IterSpace.sm) {
            Text(CostsWords.byLegSection).font(IterFont.headline).foregroundStyle(IterText.primary)
            Spacer(minLength: IterSpace.sm)
            Text(CostsWords.legCount(values.legs.count, locale: locale)).font(IterFont.subheadline).foregroundStyle(IterText.secondary)
        }
        .frame(minHeight: IterSize.hitTargetPlatform)
        .iterProbe("summary.byLegRow")
        .padding(.trailing, style == .overview ? IterSpace.sm : 0)   // the count ends where the boxes' contents do
    }

    /// The overview's last row: the foot (the fuel formula and the credits) in a disclosure of its own, closed, whose whole row opens it as By Leg's does.
    private var aboutTheseFigures: some View {
        DisclosureGroup(isExpanded: $figuresOpen) {
            foot.frame(maxWidth: .infinity, alignment: .leading).padding(.top, IterSpace.sm).padding(.horizontal, IterModuleMetrics.padding).iterProbe("overview.figures.foot")
        } label: {
            Button { figuresOpen.toggle() } label: {
                Text(CostsWords.aboutTheseFigures).font(IterFont.headline).foregroundStyle(IterText.primary)
                    .frame(maxWidth: .infinity, minHeight: IterSize.hitTargetPlatform, alignment: .leading)
                    .iterFocusRing(cornerRadius: IterRadius.control)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
        }
        .iterProbe("overview.figures")
    }

    private var foot: some View {
        VStack(alignment: .leading, spacing: IterSpace.xs) {
            ForEach(footLines, id: \.self) { line in
                Text(line).font(IterFont.footnote).foregroundStyle(IterText.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// A part's name over its content: `footnote` semibold in secondary, a header to VoiceOver (as the panel's list headers).
    private func titled<Content: View>(_ part: Part, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: IterSpace.sm) {
            if let title = Self.sectionTitle(part) {
                Text(title).font(IterFont.footnoteSemibold).foregroundStyle(IterText.secondary).accessibilityAddTraits(.isHeader)
            }
            content()
        }
    }
}

/// Words only Summary puts on screen (DESIGN 2.12; frames 16 and 17). The Vehicle and Economy rows' names are Trip Settings' own
/// (`CostsWords.vehicleRow`, `.economyRow`): the same rows.
extension CostsWords {
    static let vehicleAndPriceSection = "Vehicle and Price"
    static let daysSection = "Days"
    static let byLegSection = "By Leg"
    static let aboutTheseFigures = "About These Figures"
    static let legColumn = "Leg"
    /// The overview's Fuel with a price missing: a value of its own, so it starts with a capital (`noPrice` ends a line).
    static let noPriceValue = "No price"
    /// "5 legs", beside By Leg.
    static func legCount(_ count: Int, locale: Locale) -> String { "\(count.formatted(.number.locale(locale))) \(count == 1 ? "leg" : "legs")" }
}
