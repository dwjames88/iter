import SwiftUI
import IterCosts
import IterFeatures
import IterModel
import IterPlan
import IterSky
import IterUI

/// A trip (DESIGN 2.5; wireframes 06, 10, 11): the header with its four facts, the readiness line, the day strip, the day's title and
/// light bar, and the day as a timeline. The same view fills the iPhone sheet, the iPad sidebar and the Mac and iPad inspector; it takes
/// the width it is given. Read-only over `BuildModel`: every time is the scheduler's, cut to the minute the way the screen shows it, so each
/// row's time is the one above plus the duration shown between them. A tap on a stop asks `AppNavigator` for its place card.
///
/// The bar (Back, Share, More) is `PanelRoot`'s.
public struct TripView: View {
    let models: PanelModels
    let tripID: UUID
    var detent: PanelDetent = .large

    @Environment(\.locale) private var locale
    @Environment(\.panelPresentation) private var presentation
    @Environment(\.panelOffersStartTrip) private var offersStartTripHere
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var openLeave: String?
    @FocusState private var priceFocused: Bool
    @State private var addPrice = AddPriceSequence()

    public init(models: PanelModels, tripID: UUID, detent: PanelDetent = .large) {
        self.models = models
        self.tripID = tripID
        self.detent = detent
    }

    /// The trip with the arithmetic of one Leave row open, as a tap on the row leaves it (the iPhone's disclosure under the row).
    init(models: PanelModels, tripID: UUID, openLeave: String) {
        self.init(models: models, tripID: tripID)
        _openLeave = State(initialValue: openLeave)
    }

    private var model: BuildModel { models.buildModel(for: tripID) }
    /// The trip's cost model, made by the window with the container's one store; nil with no store (a live container), which draws nothing of cost.
    private var costs: TripCostsModel? { models.costsModel(for: tripID) }
    private var today: LocalDay { models.library.today }
    /// The trip's moves through the navigator; nil where the container has no costs store, and then nothing that needs one is drawn.
    private var actions: TripActions? { Self.actions(models: models, tripID: tripID) }

    public var body: some View {
        if detent != .small {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        PanelStateNotes(models: models, showsSample: false)
                        if let header = model.header { content(header) } else { notFound }
                    }
                    .padding(.horizontal, PanelMetrics.margin)
                    .padding(.bottom, 24)
                }
                .scrollBounceBehavior(.basedOnSize)
                .onAppear {
                    model.open()
                    models.showsCosts(for: tripID)
                    addPrice.scrollTo = { id in withAnimation { proxy.scrollTo(id, anchor: .top) } }
                    addPrice.focus = { priceFocused = true }
                }
                // The build model is the trip's, not the page's: it opens when the trip does and closes when the trip leaves the path (`PanelModels.tripOpened`/`tripClosed`).
                .onDisappear { models.hidesCosts(for: tripID) }
                // Add Price is one path: a drive's button, the place card and a Go module all ask the navigator (`addPrice(trip:)`), and the trip screen answers the
                // request with its own scroll-then-focus.
                .onChange(of: models.navigator.addPriceRequest) {
                    Self.answerAddPriceRequest(for: tripID, navigator: models.navigator, sequence: addPrice)
                }
            }
        }
    }

    // MARK: Content

    @ViewBuilder private func content(_ header: BuildHeader) -> some View {
        headerView(header, isLoadingDrives: model.rows.contains(where: TripTimeline.isLoadingDrive))
        if let costs, let bar = costs.bar { costsBar(bar, costs) }
        readinessRow(header)
        if model.stops.isEmpty {
            ContentUnavailableView {
                Label(String(localized: "No stops yet", locale: locale), systemImage: "point.bottomleft.forward.to.point.topright.scurvepath")
            } description: {
                Text("Add a saved place, or search and choose Add to Trip.")
            } actions: {
                // The empty trip's one way forward: search, then choose Add to Trip on the place's card.
                Button("Add Stop") { models.navigator.beginSearch() }.buttonStyle(PanelCapsuleStyle())
            }
        } else {
            let items = TripTimeline.items(day: model.selectedDay ?? 0, rows: model.rows, locale: locale, unit: header.distanceUnit, today: today)
            dayStrip
            // The Day pane replaces the title (DESIGN 2.5), with the cost half where the trip has a cost model and the schedule's half alone where it has none.
            if let day = dayHeader { dayBlock(day) }
            timeline(items)
        }
    }

    /// A trip opens from the library at once, so a model with no header is a trip that is not there (deleted while its page was open).
    private var notFound: some View {
        ContentUnavailableView {
            Label(String(localized: "Trip not found", locale: locale), systemImage: "point.bottomleft.forward.to.point.topright.scurvepath")
        } description: {
            Text("This trip is no longer in your library.")
        }
    }

    // MARK: Placement of the road-trip views (TC8)

    /// What the trip's controls ask of the navigator (DESIGN 2.5): the bar's Choose Vehicle, the bar's Summary row and the header's Days pair, Trip Settings,
    /// and a drive's Add Price. nil where the container has no costs store, so nothing here is drawn or reachable in a live library.
    static func actions(models: PanelModels, tripID: UUID) -> TripActions? {
        guard models.navigator.hasCostsStore, models.costsModel(for: tripID) != nil else { return nil }
        return TripActions(tripID: tripID, navigator: models.navigator)
    }

    /// What the trip screen does when `addPriceRequest` changes: the sequence, for this trip's request only.
    static func answerAddPriceRequest(for tripID: UUID, navigator: AppNavigator, sequence: AddPriceSequence) {
        if navigator.addPriceTrip == tripID { sequence.request() }
    }

    /// The id the Costs bar scrolls to and is probed by.
    static let costsBarID = "trip.costsBar"

    /// The Day pane of day `day` (0-based): the schedule's facts with the model's costs, or, with no cost model, the schedule's half alone.
    static func dayPane(day: Int, build: BuildModel, costs: TripCostsModel?, deviceZone: TimeZone, today: LocalDay, locale: Locale) -> DayPane? {
        guard let schedule = build.dayFacts.first(where: { $0.dayIndex == day }) else { return nil }
        if let costs, costs.days.indices.contains(day) { return DayPane(schedule, costs.days[day], deviceZone: deviceZone, today: today) }
        // No cost model (a live container, until its saved store arrives): the schedule's half alone, from the plan.
        guard let d = dayHeaderFor(day, in: build) else { return nil }
        let figures = scheduleOnlyFigures(d, unit: build.header?.distanceUnit ?? .miles, isLoadingDrives: build.isLoadingDrives, locale: locale)
        return DayPane(schedule, figures, deviceZone: deviceZone, today: today, showsCosts: false)
    }

    private static func dayHeaderFor(_ day: Int, in build: BuildModel) -> BuildDayHeader? {
        build.rows.lazy.compactMap { row -> BuildDayHeader? in if case .dayHeader(let h) = row.kind, h.index == day { h } else { nil } }.first
    }

    /// The day's driving and distance from the plan (the shown minutes the rows add up to; the legs' tenths), "–" while a drive is worked out, in the
    /// carrier the pane takes; the cost pairs in it are never drawn (`showsCosts: false`).
    private static func scheduleOnlyFigures(_ d: BuildDayHeader, unit: DistanceUnit, isLoadingDrives: Bool, locale: Locale) -> DayCostValues {
        let minutes: Int? = isLoadingDrives ? nil : d.drivingShownMinutes
        let tenths: Int? = isLoadingDrives ? nil : d.distanceTenths
        let none = CostPairValue(label: "", value: "–", caption: nil, spoken: "")
        return DayCostValues(dayIndex: d.index, distance: CostsText.distance(miles: tenths, kilometers: tenths, unit: unit, locale: locale),
                             distanceSpoken: CostsWords.spokenDistance(tenths: tenths, unit: unit), fuel: none, lodging: none, dayTotal: none, gasLine: nil,
                             noPlaceToStay: false, drivesEstimated: d.hasEstimatedDrive, drivingMinutes: minutes,
                             driving: CostsText.drivingTotal(minutes: minutes, locale: locale),
                             drivingSpoken: minutes.map { CostsWords.spokenDuration(minutes: $0) } ?? CostsWords.spokenUnknown)
    }

    /// "Moon 4%", under a light bar: only on a day that has one (DESIGN 2.5, Light bar; it was a pair of the day title).
    static func moonCaption(_ d: BuildDayHeader, hasPhotoStop: Bool, locale: Locale) -> String? {
        guard hasPhotoStop, let moon = d.moonIllumination else { return nil }
        return String(localized: "Moon \(NumberText.percent(moon, locale: locale))", locale: locale, comment: "The day's Moon under the light bar, e.g. Moon 4%")
    }

    /// The cost model's fuel lines for the drive at `index` (its place in the trip's drives), when it has a fuel line to draw: none with no vehicle, none
    /// while the drive loads.
    private func fuelValue(forDriveAt index: Int) -> DriveFuelValue? {
        guard let costs, costs.driveFuel.indices.contains(index) else { return nil }
        let value = costs.driveFuel[index]
        return value.fuelLine == nil ? nil : value
    }

    /// The Costs bar (DESIGN 2.5): Fuel, Lodging and Total, the gas price line and Your price, the Summary row. Every figure is the model's; a price typed here
    /// is written through the model, so every figure on the screen changes in the same frame.
    private func costsBar(_ bar: CostsBarValues, _ costs: TripCostsModel) -> some View {
        CostsBar(bar, priceFocus: $priceFocused, onOpenSummary: { actions?.openSummary() }, onChooseVehicle: { actions?.chooseVehicle() },
                 onCommitPrice: costs.setYourPrice, onUseAverages: costs.clearYourPrice, onUseLastPrice: costs.useLastPrice)
            .id(Self.costsBarID)
            .iterProbe(Self.costsBarID)
    }

    // MARK: Header

    /// While a drive of the trip is being worked out, the totals that depend on it are "–" (DESIGN 2.5 States).
    private func headerView(_ h: BuildHeader, isLoadingDrives: Bool) -> some View {
        let facts = Self.headerFacts(h, costsHeader: costs?.header, isLoadingDrives: isLoadingDrives, today: today, locale: locale, opensSummary: actions != nil)
        return VStack(alignment: .leading, spacing: 8) {
            let name = Text(h.name).font(IterFont.name).foregroundStyle(IterText.primary).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                .iterProbe("header.name")
            // The one button beside the name: Start Trip while the trip starts today or tomorrow, else Trip Settings (DESIGN 2.5 Header). When the text size or the
            // name leaves no room for it, it goes under the name; the name is never shortened for a button, and with Start Trip showing Trip Settings is in the
            // readiness line's row.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 12) { name; Spacer(minLength: 0); nameLineButton(h) }
                VStack(alignment: .leading, spacing: 8) { name; nameLineButton(h) }
            }
            HeaderPairs(facts: facts, onTap: actions.map { a in { a.openSummary() } }).environment(\.iterProbePrefix, "header.")
        }
    }

    @ViewBuilder private func nameLineButton(_ h: BuildHeader) -> some View {
        if offersStartTrip(h) { startTrip(h) } else if actions != nil { tripSettingsButton }
    }

    /// Start Trip is offered when the first day is today or tomorrow (DESIGN 2.5) and this surface starts Go from a trip.
    private func offersStartTrip(_ h: BuildHeader) -> Bool { offersStartTripHere && Self.showsStartTrip(firstDay: h.startDay, today: today) }

    /// Trip Settings: a capsule with `slider.horizontal.3` and the words, never the symbol alone (DESIGN 2.5 Header). The house capsule (the control fill, 44 pt on iOS).
    private var tripSettingsButton: some View {
        Button { actions?.openTripSettings() } label: {
            Label(String(localized: "Trip Settings", locale: locale, comment: "The trip header's button that opens Trip Settings"), systemImage: "slider.horizontal.3")
                .font(IterFont.subheadline.weight(.medium)).lineLimit(stacksTheHeader ? 2 : 1).fixedSize(horizontal: !stacksTheHeader, vertical: true)
        }
        .buttonStyle(PanelCapsuleStyle())
        .iterProbe("header.tripSettings")
    }

    /// The readiness line's row: while Start Trip shows beside the name, Trip Settings leads this row as a labelled button (DESIGN 2.5 Header).
    @ViewBuilder private func readinessRow(_ h: BuildHeader) -> some View {
        if offersStartTrip(h), actions != nil {
            if stacksTheHeader {
                // From accessibility1 the button takes most of the width: the line goes under it, whole, instead of down a column of its own.
                VStack(alignment: .leading, spacing: 8) {
                    tripSettingsButton
                    readiness(h).fixedSize(horizontal: false, vertical: true).iterProbe("trip.readiness")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .iterProbe("trip.readinessRow")
            } else {
                HStack(alignment: .center, spacing: 12) {
                    tripSettingsButton
                    readiness(h).fixedSize(horizontal: false, vertical: true).iterProbe("trip.readiness")
                    Spacer(minLength: 0)
                }
                .iterProbe("trip.readinessRow")
            }
        } else {
            readiness(h).iterProbe("trip.readiness").iterProbe("trip.readinessRow")
        }
    }

    /// From `accessibility1` the kit stacks the pairs; the header's button and its line stack with them.
    private var stacksTheHeader: Bool { typeSize >= .accessibility1 }

    /// The header's four pairs (DESIGN 546): one row of four equal columns when every value (and label) fits a column on one line, else two rows of
    /// two; a value is never wrapped, shortened or shrunk. From `accessibility1` the kit stacks the pairs as it always has. The fit is asked of
    /// the layout, not guessed: the first form carries a row of four columns, hidden, each as wide as the widest text of the header, and
    /// `ViewThatFits` takes it only when that row fits the width.
    private struct HeaderPairs: View {
        let facts: [FactPairs.Fact]
        /// Days opens Summary where the host can push it; the other three pairs are plain readouts (`isTappable` is false for them).
        var onTap: (() -> Void)?
        @Environment(\.dynamicTypeSize) private var typeSize

        private func pairs(columns: Int) -> FactPairs {
            let tap: ((FactPairs.Fact.ID) -> Void)? = onTap.map { open in { (_: FactPairs.Fact.ID) in open() } }
            return FactPairs(facts, columns: columns, onTap: tap)
        }

        var body: some View {
            if typeSize >= .accessibility1 {
                pairs(columns: 4)
            } else {
                ViewThatFits(in: .horizontal) {
                    ZStack(alignment: .topLeading) {
                        columnsOfTheWidestText
                        pairs(columns: 4)
                    }
                    pairs(columns: 2)
                }
            }
        }

        /// What four equal columns need: the kit's value and label fonts, on one line, in each of the four.
        private var columnsOfTheWidestText: some View {
            HStack(alignment: .top, spacing: 8) {
                ForEach(0..<4, id: \.self) { _ in
                    ZStack(alignment: .leading) {
                        ForEach(facts) { fact in
                            Text(fact.value).font(IterFont.value.monospacedDigit()).fixedSize()
                            Text(fact.label).font(IterFont.label).fixedSize()
                        }
                    }
                }
            }
            .hidden()
        }
    }

    /// The header's four pairs: Dates, Stops (Days where the trip has a cost model: "4 · 3 nights"), Driving, Distance.
    static func headerFacts(_ h: BuildHeader, costsHeader: TripHeaderCostValues?, isLoadingDrives: Bool, today: LocalDay, locale: Locale, opensSummary: Bool) -> [FactPairs.Fact] {
        let second: FactPairs.Fact = if let costsHeader {
            .init(String(localized: "Days", locale: locale), costsHeader.days, isTappable: opensSummary)
        } else {
            .init(String(localized: "Stops", locale: locale), h.stopCount.formatted(.number.locale(locale)), isTappable: false)
        }
        return [
            .init(String(localized: "Dates", locale: locale), TimeText.dateRange(from: h.startDay, to: h.endDay, today: today, locale: locale), isTappable: false),
            second,
            .init(String(localized: "Driving", locale: locale), isLoadingDrives ? "–" : TimeText.shortDuration(h.drivingSeconds, locale: locale), isTappable: false),
            .init(String(localized: "Distance", locale: locale), Self.distanceText(h, isLoadingDrives: isLoadingDrives, locale: locale), isTappable: false),
        ]
    }

    /// The header's Distance: the sum of the days' distances in tenths of the trip's unit, "432.7 mi" (6.1, RP21), with no "about"; "–" while a drive is
    /// being worked out and when a leg's distance is unknown.
    static func distanceText(_ h: BuildHeader, isLoadingDrives: Bool, locale: Locale) -> String {
        guard !isLoadingDrives, let tenths = h.distanceTenths else { return "–" }
        return CostsText.distance(miles: tenths, kilometers: tenths, unit: h.distanceUnit, locale: locale)
    }

    /// Start Trip: when the first day is today or tomorrow (DESIGN 2.5). Go starts in phase 2; the button holds its place.
    @ViewBuilder private func startTrip(_ h: BuildHeader) -> some View {
        if offersStartTrip(h) {
            Button { Self.startTrip(models: models) } label: { Text("Start Trip").font(IterFont.headline) }
                .buttonStyle(PanelCapsuleStyle(isProminent: true, width: PanelMetrics.startTripWidth))
                .iterProbe("header.startTrip")
        }
    }

    /// What Start Trip does: Go becomes the root and the sheet drops to the tray (`AppNavigator.startGo`). That entry takes no trip: Go starts the trip it
    /// finds on its own, not necessarily the one this header belongs to (not proven here).
    static func startTrip(models: PanelModels) { models.navigator.startGo() }

    /// Whether the header offers Start Trip: the trip's first day is today or tomorrow, on every platform (R11-12).
    static func showsStartTrip(firstDay: LocalDay, today: LocalDay) -> Bool {
        (0...1).contains(today.days(until: firstDay))
    }

    /// "Sample data · forecasts for all 9 stops · drives estimated": one status line, led by the flask in sample mode and a check otherwise.
    private func readiness(_ h: BuildHeader) -> some View {
        let p = model.conditionsProgress
        var parts: [String] = []
        if models.isSample { parts.append(String(localized: "Sample data", locale: locale)) }
        if p.totalStops > 0 {
            if p.isComplete {
                parts.append(String(localized: "forecasts for all \(p.totalStops) stops", locale: locale))
            } else if p.waitingStops > 0 {
                parts.append(String(localized: "\(InflectedCount.stops(p.waitingStops, locale: locale)) waiting for a forecast", locale: locale))
            } else {
                parts.append(String(localized: "\(InflectedCount.stops(p.improvingStops, locale: locale)) on a quick forecast", locale: locale))
            }
        }
        switch model.packState {
        case .ready(let at): parts.append(String(localized: "offline pack built \(TimeText.time(at, in: model.startPlace?.timeZone ?? models.deviceZone, locale: locale))", locale: locale))
        case .failed: parts.append(String(localized: "offline pack could not be built", locale: locale))
        case .none, .building, .sampleData, .unavailable: break
        }
        if h.drivingIncludesEstimate { parts.append(String(localized: "drives estimated", locale: locale)) }
        let failed = model.packState == .failed
        let symbol = models.isSample ? PanelSymbol.flask : (failed ? "exclamationmark.triangle" : "checkmark.circle")
        return Label(parts.joined(separator: " · "), systemImage: symbol)
            .font(IterFont.footnote).foregroundStyle(failed ? AnyShapeStyle(IterTone.warning) : AnyShapeStyle(IterText.secondary))
            .frame(minHeight: 20)
    }

    // MARK: Day strip and title

    private var dayStrip: some View {
        let days = model.dayItems.map { item in
            DayStrip.Day(id: item.index, title: "\(TimeText.weekday(item.date, locale: locale)) \(TimeText.dayNumber(item.date, locale: locale))",
                         subtitle: InflectedCount.stops(item.stopCount, locale: locale), bestScore: item.bestScore, hasConflict: item.hasConflict,
                         isToday: item.date == today)
        }
        return DayStrip(days, selection: Binding(get: { model.selectedDay }, set: { model.selectDay($0) }))
    }

    var dayHeader: BuildDayHeader? {
        model.rows.lazy.compactMap { row -> BuildDayHeader? in
            if row.day == model.selectedDay, case .dayHeader(let h) = row.kind { h } else { nil }
        }.first
    }

    /// The day's block with a cost model: the Day pane in place of the title, then, on a day with a Photo stop, the light bar with the day's Moon under its labels,
    /// trailing. A day with no Photo stop has neither (DESIGN 2.5).
    @ViewBuilder private func dayBlock(_ d: BuildDayHeader) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let pane = Self.dayPane(day: d.index, build: model, costs: costs, deviceZone: models.deviceZone, today: today, locale: locale) {
                pane.environment(\.iterProbePrefix, "day.").iterProbe("trip.dayPane")
            }
            if TripTimeline.hasPhotoStop(day: d.index, rows: model.rows) {
                lightBar(d)
                if let moon = Self.moonCaption(d, hasPhotoStop: true, locale: locale) {
                    Text(moon).font(IterFont.caption).foregroundStyle(IterText.secondary).iterProbe("day.moonCaption")
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
        }
    }

    /// The day's light, with its labels from the stops whose windows the bar outlines (the first light stop's sunrise, the last's sunset).
    private func lightBar(_ d: BuildDayHeader) -> some View {
        let zone = d.timeZone, m = d.light.morning, e = d.light.evening
        let windows = model.stops.filter { $0.windowStart != nil && stopDay($0) == d.index }.compactMap { s in
            s.windowStart.flatMap { start in s.windowEnd.map { TimeSpan(start: start, end: $0) } }
        }
        let day = LightBar.Day(start: d.date.start(in: zone), end: d.date.adding(days: 1).start(in: zone), zone: zone, civilDawn: m?.civilDawn, sunrise: m?.sunrise,
                               goldenMorningEnd: m?.sixDegreesUp, goldenEveningStart: e?.sixDegreesDown, sunset: e?.sunset, civilDusk: e?.civilDusk)
        return LightBar(day: day, windows: windows, now: d.date == LocalDay(models.now, in: zone) ? models.now : nil,
                        labels: .sun(sunrise: m?.sunrise, sunset: e?.sunset), summary: lightSummary(d, m, e))
            .iterProbe("day.lightBar")
    }

    private func stopDay(_ s: BuildStop) -> Int? {
        model.rows.first { if case .stop(let x) = $0.kind { x.id == s.id } else { false } }?.day
    }

    /// "Light on Thursday, December 10. Sunrise 7:25 AM at Mesa Arch. Sunset 4:56 PM at Delicate Arch."
    private func lightSummary(_ d: BuildDayHeader, _ m: DayLightSpans.Morning?, _ e: DayLightSpans.Evening?) -> String {
        func name(_ id: UUID?) -> String { model.stops.first { $0.id == id }?.name ?? "" }
        var parts = [String(localized: "Light on \(TimeText.longDay(d.date, locale: locale)).", locale: locale)]
        if let rise = m?.sunrise { parts.append(String(localized: "Sunrise \(TimeText.time(rise, in: d.timeZone, locale: locale)) at \(name(m?.stopID)).", locale: locale)) }
        if let set = e?.sunset { parts.append(String(localized: "Sunset \(TimeText.time(set, in: d.timeZone, locale: locale)) at \(name(e?.stopID)).", locale: locale)) }
        return parts.joined(separator: " ")
    }

    // MARK: Timeline

    /// The day's rows, then Add Stop on the spine at its end. A leg's Leave and Drive rows are one element for VoiceOver (DESIGN 4.4).
    private func timeline(_ items: [TimelineItem]) -> some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(items.indices, id: \.self) { i in row(items, i) }
            AddStopRow(spine: .end)
        }
        .timelineColumn()
        .padding(.top, 4)
    }

    private func spine(_ i: Int, of count: Int) -> TimelineSpine { i == 0 ? .start : .through }

    @ViewBuilder private func row(_ items: [TimelineItem], _ i: Int) -> some View {
        let item = items[i], s = spine(i, of: items.count)
        switch item.kind {
        case .spare(let free, let leaveBy, let zone): SpareRow(freeAt: free, leaveBy: leaveBy, zone: zone, spine: s)
        case .leave(let leave):
            // The sentence speaks the leave and the drive after it (a leave and its drive are one element, DESIGN 4.4); the Drive row is hidden from
            // VoiceOver where a Leave row goes before it.
            VStack(spacing: 0) {
                leaveRow(item.id, leave, spine: s)
                if openLeave == item.id, presentation == .sheet, let arithmetic = leave.arithmetic {
                    TimelineDetailRow { LeaveArithmetic(arithmetic).padding(.vertical, 8) }
                }
            }
            .timelineLeg(spoken: leave.spoken)
        case .drive(let d):
            // After a stop with no time spent at it there is no Leave row: the drive is its own element and says what it shows.
            let fuel = fuelValue(forDriveAt: d.index)
            let hasLines = fuel != nil || !d.lines.isEmpty
            VStack(spacing: 0) {
                DriveRow(leave: d.rowInstants.leave, park: d.rowInstants.park, distance: d.distance, basis: d.basis, hasLines: hasLines, spine: s)
                    .accessibilityHidden(isSpokenByLeave(items, i))
                    .iterProbe("drive.\(d.index).row")
                // The lines are a row of their own, outside the leg's spoken element (so the leg's sentence carries no fuel and nothing is read twice): the
                // leg's fuel first, as DESIGN 4.4 orders them, then the clock the drive enters.
                if hasLines {
                    DriveLinesRow(spine: s) {
                        if let fuel { DriveFuelLines(fuel, onAddPrice: { actions?.addPrice() }).iterProbe("drive.\(d.index).fuel") }
                        ForEach(d.lines, id: \.self) { DriveLine($0).iterProbe("drive.\(d.index).zone") }
                    }
                    .iterProbe("drive.\(d.index).linesRow")
                }
            }
        case .driveLoading: DriveRow(spine: s)
        case .skipped(let name): SkippedStopRow(name: name, spine: s)
        case .park(let park, let next, let zone, let hasWalkIn):
            if let park, let next { ParkRow(park: park, next: next, zone: zone, hasWalkIn: hasWalkIn, spine: s) }
            else { ParkRow(time: TimelineTime("–:––", weight: .quiet), hasWalkIn: hasWalkIn, spine: s) }
        case .walkIn(let arriveBy, let setUpBy, let zone): WalkInRow(arriveBy: arriveBy, setUpBy: setUpBy, zone: zone, spine: s)
        case .setUp(let setUpBy, let start, let zone): SetUpRow(setUpBy: setUpBy, windowStart: start, zone: zone, spine: s)
        case .stop(let stop, let arriveBy): stopRow(stop, arriveBy: arriveBy, spine: s)
        }
    }

    /// Leave: the arithmetic opens as a disclosure under the row in the sheet (iPhone) and as a popover in a sidebar or inspector (Mac, iPad).
    @ViewBuilder private func leaveRow(_ id: String, _ leave: TimelineItem.Leave, spine: TimelineSpine) -> some View {
        let toggle: (() -> Void)? = leave.arithmetic == nil ? nil : { openLeave = openLeave == id ? nil : id }
        Group {
            if let leaveBy = leave.leaveBy {
                LeaveRow(leaveBy: leaveBy, zone: leave.zone, title: leave.title, detail: leave.detail, paneDay: leave.paneDay, today: leave.today, spine: spine, action: toggle)
            } else { LeaveRow(time: TimelineTime("–:––"), title: leave.title, detail: leave.detail, spine: spine) }
        }
        .popover(isPresented: Binding(get: { openLeave == id && presentation != .sheet }, set: { if !$0 { openLeave = nil } })) {
            if let arithmetic = leave.arithmetic { LeaveArithmetic(arithmetic).padding(PanelMetrics.margin).frame(minWidth: PanelMetrics.arithmeticPopoverWidth) }
        }
    }

    /// The Drive row at `i` is read as part of the Leave row before it (past any skipped stops the leg bridges).
    private func isSpokenByLeave(_ items: [TimelineItem], _ i: Int) -> Bool {
        var before = i - 1
        while before >= 0, case .skipped = items[before].kind { before -= 1 }
        if before >= 0, case .leave = items[before].kind { return true }
        return false
    }

    @ViewBuilder private func stopRow(_ s: BuildStop, arriveBy: Date?, spine: TimelineSpine) -> some View {
        if s.kind == .light, let start = s.windowStart, let end = s.lightEndsAt {
            StopRow(window: s.session, start: start, end: end, zone: s.timeZone, number: s.number, name: s.name, chip: chip(s, start: start),
                    terrainNote: s.terrainNote.map { RowText.terrainNote(minutes: $0.minutes, isMorning: $0.side == .start, locale: locale) },
                    spine: spine, action: { open(s) })
        } else {
            let plate = TripTimeline.plate(s)
            Button { open(s) } label: {
                PlaceStopRow(time: placeTime(s, arriveBy: arriveBy), number: plate.number, symbol: plate.symbol, title: s.name,
                             subtitle: placeLine(s, planned: arriveBy != nil), spine: spine)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
    }

    /// A tap on a stop's row selects the stop (DESIGN 2.5): its place becomes the card and its card is pushed in the stop's stack (the
    /// sheet, the iPad sidebar, the Mac inspector). The shell's map then selects the plate and reveals it (`Shell2Map`).
    private func open(_ s: BuildStop) { models.selectStop(trip: tripID, stop: s.id) }

    /// The compact chip of a stop: the stop's own window and score; loading while a forecast is on its way, dashed while it is a quick one.
    private func chip(_ s: BuildStop, start: Date) -> PlaceRowView.Chip {
        var state: ScoreChip.State = []
        if s.score == nil { state.insert(.loading) } else if s.isProvisional { state.insert(.lowConfidence) }
        return PlaceRowView.Chip(kind: s.session, time: start, zone: s.timeZone, score: s.score, state: state,
                                 band: s.score.flatMap { PanelMapping.band(LightBand(score: $0)) })
    }

    /// A lodging or waypoint's lane time: its fixed arrival, or "about" over the estimated one; one that opens a day and is timed backward
    /// shows its arrive-by like a planned stop, no "about"; a stop without a time has none.
    private func placeTime(_ s: BuildStop, arriveBy: Date?) -> TimelineTime {
        TripTimeline.laneTime(s, arriveBy: arriveBy, device: models.deviceZone, locale: locale)
    }

    private func placeLine(_ s: BuildStop, planned: Bool) -> String? {
        if s.kind == .light { return s.issues.first?.message(locale: locale) }
        var parts: [String] = []
        if s.fixedArrival != nil, let t = s.time { parts.append(String(localized: "by \(TimeText.time(t, in: s.timeZone, locale: locale))", locale: locale)) }
        else if !planned { parts.append(String(localized: "no fixed time", locale: locale)) }
        if s.dwellMinutes > 0 { parts.append(String(localized: "\(TimeText.shortDuration(TimeInterval(s.dwellMinutes) * 60, locale: locale)) stop", locale: locale)) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// A drive's Add Price (DESIGN 4.4): bring the Costs bar into view, then focus Your price on the next turn of the main actor.
@MainActor final class AddPriceSequence {
    var scrollTo: @MainActor (String) -> Void
    var focus: @MainActor () -> Void
    private var pending: Task<Void, Never>?

    init(scrollTo: @escaping @MainActor (String) -> Void = { _ in }, focus: @escaping @MainActor () -> Void = {}) {
        self.scrollTo = scrollTo
        self.focus = focus
    }

    /// The bar scrolls into view now; the field takes focus on the next turn of the main actor, once however many requests came before it.
    func request() {
        pending?.cancel()
        scrollTo(TripView.costsBarID)
        pending = Task { @MainActor [weak self] in
            guard !Task.isCancelled, let self else { return }
            self.focus()
        }
    }

    func settle() async { await pending?.value }
}

/// The moves the trip screen makes through the navigator, each a call of the hosts' (`AppNavigator`): a value so a test can run them without drawing.
@MainActor struct TripActions {
    let tripID: UUID
    let navigator: AppNavigator

    func chooseVehicle() { navigator.openVehicleChooser(trip: tripID) }
    func openSummary() { navigator.openSummary(trip: tripID) }
    func openTripSettings() { navigator.openTripSettings(trip: tripID) }
    /// Asks for Add Price: the navigator's request is the one path, the trip screen's `AddPriceSequence` the one thing that answers it.
    func addPrice() { navigator.addPrice(trip: tripID) }
}
