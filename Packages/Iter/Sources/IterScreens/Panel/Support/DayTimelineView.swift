import SwiftUI
import IterCosts
import IterFeatures
import IterModel
import IterPlan
import IterSky
import IterUI

/// One day's timeline as the trip screen draws it, lifted out of `TripView` (G-A, the one structural rule) so that the Mac's coming day page reuses it as it is: the day's rows,
/// then Add Stop on the spine at its end. A leg's Leave and Drive rows are one element for VoiceOver (DESIGN 4.4). Nothing here knows which layout hosts it: what the rows need
/// from the trip (its fuel figures, the Add Price request) comes in as values and closures, and every move goes through `TripEditActions` and the navigator.
struct DayTimelineView: View {
    let models: PanelModels
    let tripID: UUID
    /// The day shown: where Add Stop adds.
    let day: Int
    let items: [TimelineItem]
    /// The Leave row whose arithmetic is open (the iPhone's disclosure under the row, the popover elsewhere).
    @Binding var openLeave: String?
    /// The fuel figures of the drive at an index, nil where the drive has none.
    var fuelAt: (Int) -> DriveFuelValue? = { _ in nil }
    var onAddPrice: () -> Void = {}
    /// Leaves "Estimated" off individual drives when every drive on the day is estimated (the day's "Drives estimated" line says it once); keeps "Estimated" when a day mixes estimated and routed drives.
    var omitsUniformEstimatedBasis: Bool = false

    init(models: PanelModels, tripID: UUID, day: Int, items: [TimelineItem], openLeave: Binding<String?>, fuelAt: @escaping (Int) -> DriveFuelValue? = { _ in nil },
         onAddPrice: @escaping () -> Void = {}, startsEditing: Bool = false, omitsUniformEstimatedBasis: Bool = false) {
        self.models = models
        self.tripID = tripID
        self.day = day
        self.items = items
        _openLeave = openLeave
        self.fuelAt = fuelAt
        self.onAddPrice = onAddPrice
        self.omitsUniformEstimatedBasis = omitsUniformEstimatedBasis
        _isEditing = State(initialValue: startsEditing)
    }

    /// The basis a Drive row draws: when every drive on the day is an estimate and `omitsUniformEstimated` is on, the day's "Drives estimated" note says it once and each drive omits "Estimated"; when a day mixes estimated and routed drives, each estimated drive keeps "Estimated".
    static func drawnBasis(for drive: TimelineItem.Drive, in items: [TimelineItem], omitsUniformEstimated: Bool) -> String? {
        guard omitsUniformEstimated, drive.isEstimate else { return drive.basis }
        let drives = items.compactMap { item -> TimelineItem.Drive? in if case .drive(let d) = item.kind { d } else { nil } }
        let hasLoading = items.contains { if case .driveLoading = $0.kind { true } else { false } }
        return (!hasLoading && !drives.isEmpty && drives.allSatisfy(\.isEstimate)) ? nil : drive.basis
    }

    @Environment(\.locale) private var locale
    @Environment(\.panelPresentation) private var presentation
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// The compact layout's Edit mode (DESIGN 4.4: "an Edit mode on iPhone"): stop rows show a grab handle and drag. The regular layouts drag by the whole row.
    @State private var isEditing = false

    private var model: BuildModel { models.buildModel(for: tripID) }
    private var actions: TripEditActions { TripEditActions(models: models, tripID: tripID) }
    private var isCompact: Bool { sizeClass == .compact }
    private var allowsDrag: Bool { !isCompact || isEditing }
    /// A stop row's context menu is offered everywhere but in the iPhone's Edit mode, where a hold lifts the row to drag it instead of opening a menu (DESIGN 4.4: Edit is for
    /// reordering). The same moves stay reachable outside Edit mode, and by VoiceOver's actions in it.
    static func offersMenu(isCompact: Bool, isEditing: Bool) -> Bool { !(isCompact && isEditing) }
    private var stopCount: Int { items.filter { if case .stop = $0.kind { true } else { false } }.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if isCompact, stopCount >= 2 { editLine }
            timeline(items)
        }
    }

    /// "Edit" / "Done" on a line of its own above the timeline, at caption height: the 44 pt target extends past the text invisibly, so the line costs a line of text.
    private var editLine: some View {
        Button(isEditing ? String(localized: "Done", locale: locale) : String(localized: "Edit", locale: locale)) { isEditing.toggle() }
            .buttonStyle(.borderless)
            .font(IterFont.caption.weight(.semibold))
            .padding(.vertical, 14)
            .contentShape(.rect)
            .padding(.vertical, -14)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.bottom, 4)
            .iterProbe("trip.editLine")
    }

    /// The day's rows, then Add Stop on the spine at its end. A leg's Leave and Drive rows are one element for VoiceOver (DESIGN 4.4).
    ///
    /// A plain `VStack`, not a lazy one: this stack sits inside the trip page's own `LazyVStack` (`TripView`, `DayPage`), and with two lazy stacks one in the other the iPhone's sheet,
    /// grown past medium on Canyon Country's Day 1, ended in one layout pass that did not return (the real-input rig's flow 8b: the main thread blocked for 30 s and more, in
    /// `LazyStack.measureEstimates` four deep). With these rows in a `VStack` the same drag answered every time. A day has tens of rows, and the page's own stack stays lazy by day.
    private func timeline(_ items: [TimelineItem]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(items.indices, id: \.self) { i in row(items, i) }
            AddStopHost(models: models, tripID: tripID, day: day) { open in AddStopRow(spine: .end, action: open) }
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
            let fuel = fuelAt(d.index)
            let hasLines = fuel != nil || !d.lines.isEmpty
            VStack(spacing: 0) {
                DriveRow(leave: d.rowInstants.leave, park: d.rowInstants.park, distance: d.distance,
                         basis: Self.drawnBasis(for: d, in: items, omitsUniformEstimated: omitsUniformEstimatedBasis), hasLines: hasLines, spine: s)
                    .accessibilityHidden(isSpokenByLeave(items, i))
                    .iterProbe("drive.\(d.index).row")
                // The lines are a row of their own, outside the leg's spoken element (so the leg's sentence carries no fuel and nothing is read twice): the
                // leg's fuel first, as DESIGN 4.4 orders them, then the clock the drive enters.
                if hasLines {
                    DriveLinesRow(spine: s) {
                        if let fuel { DriveFuelLines(fuel, onAddPrice: onAddPrice).iterProbe("drive.\(d.index).fuel") }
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
        case .stop(let stop, let arriveBy): editable(stopRow(stop, arriveBy: arriveBy, spine: s), stop: stop)
        }
    }

    // MARK: Editing a stop in place

    /// A stop's row with its moves: the context menu (right-click, long-press) and VoiceOver's actions, the keys, and the drag and drop. Every move is a
    /// `TripEditActions` value, one undo step named by the menu's own word.
    @ViewBuilder private func editable(_ row: some View, stop s: BuildStop) -> some View {
        let edits = actions.edits(for: s.id)
        let base = HStack(spacing: 8) {
            row
            if isEditing, isCompact { Image(systemName: "line.3.horizontal").foregroundStyle(IterText.secondary).accessibilityHidden(true) }
        }
        .modifier(RowMenu(offered: Self.offersMenu(isCompact: isCompact, isEditing: isEditing)) { menu(edits, stop: s.id) })
        .accessibilityActions { accessibilityMoves(edits, stop: s.id) }
        .modifier(StopRowDrop(actions: actions, tripID: tripID, stop: s.id))
        .focusable()
        .onKeyPress(keys: [.upArrow, .downArrow, .delete, .deleteForward]) { press in
            guard let edit = TripEditActions.edit(forKey: press.key, modifiers: press.modifiers), edits.contains(edit) else { return .ignored }
            actions.perform(edit, on: s.id)
            return .handled
        }
        if allowsDrag { base.draggable(StopDrag(trip: tripID, stop: s.id)) } else { base }
    }

    @ViewBuilder private func menu(_ edits: [StopEdit], stop: UUID) -> some View {
        if edits.contains(.moveUp) { Button(TripEditActions.Words.moveUp, systemImage: "arrow.up") { actions.moveUp(stop) } }
        if edits.contains(.moveDown) { Button(TripEditActions.Words.moveDown, systemImage: "arrow.down") { actions.moveDown(stop) } }
        let days = edits.compactMap { edit -> Int? in if case .moveToDay(let d) = edit { d } else { nil } }
        if !days.isEmpty {
            Menu(TripEditActions.Words.moveToDay, systemImage: "calendar") {
                ForEach(days, id: \.self) { day in Button(actions.dayTitle(day, locale: locale) ?? "") { actions.move(stop, toDay: day) } }
            }
        }
        Divider()
        Button(TripEditActions.Words.remove, systemImage: "minus.circle", role: .destructive) { actions.removeFromTrip(stop) }
    }

    /// The same moves as VoiceOver's custom actions (DESIGN 9: Move Up, Move Down, Remove), with a Move to Day for each other day.
    @ViewBuilder private func accessibilityMoves(_ edits: [StopEdit], stop: UUID) -> some View {
        ForEach(edits, id: \.self) { edit in
            switch edit {
            case .moveUp: Button(TripEditActions.Words.moveUp) { actions.moveUp(stop) }
            case .moveDown: Button(TripEditActions.Words.moveDown) { actions.moveDown(stop) }
            case .moveToDay(let day): Button("\(TripEditActions.Words.moveToDay) \(actions.dayTitle(day, locale: locale) ?? "")") { actions.move(stop, toDay: day) }
            case .remove: Button(TripEditActions.Words.remove) { actions.removeFromTrip(stop) }
            }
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

/// A stop row as a drop target: the upper half of its card takes the dragged stop before it, the lower half after it, and while a drag is over it the card shows it will take the drop
/// (the accent's edge, the kit's focus-ring width).
private struct StopRowDrop: ViewModifier {
    let actions: TripEditActions
    let tripID: UUID
    let stop: UUID
    @State private var height: CGFloat = 0
    @State private var isTargeted = false

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            .dropDestination(for: StopDrag.self) { drags, location in
                guard let drag = drags.first, drag.trip == tripID else { return false }
                return actions.move(drag.stop, onto: stop, side: DropSide.side(atY: location.y, height: height))
            } isTargeted: { isTargeted = $0 }
            .overlay {
                if isTargeted {
                    RoundedRectangle(cornerRadius: IterRadius.module, style: .continuous)
                        .strokeBorder(IterColor.accent, lineWidth: IterStroke.focusRingWidth)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                        .iterProbe("stopRow.dropEdge")
                }
            }
    }
}

/// The row's context menu, where it is offered (`DayTimelineView.offersMenu`).
private struct RowMenu<Items: View>: ViewModifier {
    let offered: Bool
    @ViewBuilder let items: () -> Items

    func body(content: Content) -> some View {
        if offered { content.contextMenu { items() } } else { content }
    }
}
