import XCTest

/// Flows 1 to 3 of WAVE-2-PLAN section 4, on the iPhone, in the app on the rig's simulator, by real taps and keys (XCUITest). Controls are found
/// by the words a person reads on them. Each flow keeps pictures, the accessibility tree and a log of its steps as attachments (`InputEvidence`);
/// a step that cannot find its control says what was on screen instead.
///
/// What the sample data answers (read from three runs' trees): a search is judged at the map's area and the sample's places are Canyonlands', so with
/// the map in Montana both "Whitefish" and "viewpoints" find "No Results". Flow 1 (the Montana Loop's days) launches the Montana world; flows 2 and 3
/// (search, Add to Trip, Remove) launch the Canyon Country world (`InputApp.Scenario`), whose map is at Moab and whose trip "Canyon Country" has four days.
/// The day strip reads "Sat 12, 2 stops, today" and the Day pane "Day 1, Saturday, June 12"; the stop rows are below the half-height sheet and are LAZY:
/// they exist only once the sheet is dragged up and scrolled to them.
///
/// History: on candidate-4 (80ad3af3) flows 1 and 2 passed and flow 3's last step failed, because the place card's Remove did nothing (`ActionTile("Remove", ...)` had no
/// action): the rig seeing what was dead. On rebuild 32c3cd89 the card ends with "Remove from Trip" (PlaceCardView.swift removeFromTripRow), which is wired.
@MainActor
final class InputFlowsiOS: XCTestCase {
    static let bundleID = "com.dwjames.iter.ios"
    /// The sample's own recent search (Home lists it under Recents): the sample's geocoder knows "Canyonlands", so the area comes from the words and not
    /// from the map. A bare "viewpoints" found "No Results" in three runs even with the map at Moab.
    static let query = "viewpoints near Canyonlands"
    static let canyonTrip = "Canyon Country"
    private var app: XCUIApplication!
    private var ev: InputEvidence!

    override func setUp() async throws {
        continueAfterFailure = false
    }

    // MARK: Helpers

    private func start(_ flow: String, _ scenario: InputApp.Scenario = .montana) throws {
        app = try InputApp.launch(bundleID: Self.bundleID, scenario: scenario)
        ev = InputEvidence(app: app, flow: flow, attach: { [unowned self] in self.add($0) })
        ev.note("launched \(Self.bundleID) with \(InputApp.arguments(scenario).joined(separator: " "))")
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30), "the app is in the foreground")
        ev.shot("launch")
    }

    /// Waits for `element` and, when it does not appear, keeps the screen and the tree before failing.
    @discardableResult
    private func expect(_ element: XCUIElement, _ what: String, timeout: TimeInterval = 20, file: StaticString = #filePath, line: UInt = #line) -> Bool {
        let t0 = Date()
        let found = element.waitForExistence(timeout: timeout)
        ev.note("\(found ? "found" : "MISSING") \(what) after \(String(format: "%.2f", Date().timeIntervalSince(t0)))s")
        if !found {
            ev.shot("missing-\(what)")
            ev.hierarchy("missing-\(what)")
        }
        XCTAssertTrue(found, "expected \(what) on screen", file: file, line: line)
        return found
    }

    /// The Home row of a trip. (The map has a pin for each STOP, so a trip's name is its row only.)
    private func homeRow(_ name: String = "Montana Loop") -> XCUIElement { app.anyElement(labelContaining: name) }

    /// The day strip's cells, left to right ("Sat 12, 2 stops, today", "Sun 13, 3 stops", ...): from ONE snapshot.
    private func dayStrip() -> [ScreenButton] {
        app.screenButtons().filter { $0.label.range(of: #"^[A-Z][a-z]{2} [0-9]+, [0-9]+ stops?"#, options: .regularExpression) != nil }
            .sorted { $0.frame.minX < $1.frame.minX }
    }

    /// The nth day's cell (1-based) as a button, waiting up to ten seconds for the strip to have that many cells.
    private func dayCell(_ day: Int) -> XCUIElement? {
        let deadline = Date().addingTimeInterval(10)
        repeat {
            let strip = dayStrip()
            if strip.count >= day { return app.buttons.matching(NSPredicate(format: "label == %@", strip[day - 1].label)).firstMatch }
            Thread.sleep(forTimeInterval: 0.4)
        } while Date() < deadline
        return nil
    }

    /// The stops count in day `day`'s cell ("3 stops" -> 3), nil when the cell is not there.
    private func stopCount(_ day: Int) -> Int? {
        let deadline = Date().addingTimeInterval(10)
        repeat {
            let strip = dayStrip()
            if strip.count >= day {
                let part = strip[day - 1].label.components(separatedBy: ", ").first(where: { $0.hasSuffix(" stops") || $0.hasSuffix(" stop") })
                return part.flatMap { Int($0.split(separator: " ").first ?? "") }
            }
            Thread.sleep(forTimeInterval: 0.4)
        } while Date() < deadline
        return nil
    }

    /// If the app is not in the foreground, says so, wakes the device (Home), swipes up on a lock screen and activates the app again. This was written for a
    /// backgrounding that is now explained and cured in the rig (`dragSheetFull`: a drag from the full-height sheet's grabber, 16 pt from the top edge of the
    /// iPhone Duo, is a pull-down from the screen's top edge and the system answers it with the Cover Sheet; TESTING-INPUT.md, "The drag that opened the Cover
    /// Sheet"); it stays as a guard, because a system alert or a Lock Screen would show the same way.
    private func ensureForeground(_ why: String) {
        guard app.state != .runningForeground else { return }
        ev.shot("not-foreground-before-\(why)")
        ev.note((app.recoverForeground() ?? "") + " (before \(why))")
        ev.shot("after-recovery-before-\(why)")
    }

    /// Drags the sheet up by its grabber, as a person would, to full height. A sheet that is already at full height is left alone: on the iPhone Duo its grabber is
    /// 16 pt below the top edge, and this drag (to 4% of the height, 27 pt) from there is a short pull DOWN from the top edge, which SpringBoard takes for its Cover
    /// Sheet (Notification Center): the app is deactivated and the Lock Screen's wallpaper shows (`InputSheetDragiOS`, TESTING-INPUT.md). A day cell's tap makes
    /// XCUITest scroll the half-height sheet's content to reach the cell, and that scroll takes the sheet to full height: so the drag after a day tap must not run.
    private func dragSheetFull() {
        ensureForeground("the sheet drag")
        let grabber = app.buttons["Sheet Grabber"]
        guard grabber.waitForExistence(timeout: 10) else { ev.note("no Sheet Grabber to drag"); return }
        if (grabber.value as? String) == "Expanded" { ev.note("the sheet is already at full height: no drag"); return }
        let from = grabber.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.04))
        from.press(forDuration: 0.1, thenDragTo: to)
        Thread.sleep(forTimeInterval: 0.8)
        ev.note("sheet grabber value after the drag: \(grabber.value as? String ?? "?")")
    }

    /// Scrolls the full-height sheet up until `element` is hittable, by dragging a finger across it (a coordinate drag: `swipeUp()` on the sheet's scroll
    /// view made XCUITest "Open com.dwjames.iter.ios" first and time out, the second time it was used after a menu had been shown); false if it never is.
    @discardableResult
    private func scrollSheet(until element: XCUIElement, maxSwipes: Int = 10) -> Bool {
        var swipes = 0
        while !(element.exists && element.isHittable), swipes < maxSwipes {
            ensureForeground("a scroll")
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.80))
            let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.35))
            from.press(forDuration: 0.05, thenDragTo: to, withVelocity: 600, thenHoldForDuration: 0.2)
            swipes += 1
        }
        ev.note("scrolled the sheet \(swipes) time(s); target \(element.exists && element.isHittable ? "reachable" : "NOT reachable")")
        return element.exists && element.isHittable
    }

    /// A stop's title as the timeline draws it (static text; the map's pin for the same stop is a button).
    private func stopRow(_ name: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
    }

    /// Home is showing: the search field is on screen and usable, the trip's row is there, and neither Results nor the keyboard is up. (A pushed trip or
    /// card keeps Home's views in the tree under it, so "the row exists" alone says nothing; the search field is hittable only on Home, Suggestions and Results.)
    private func atHome(_ trip: String) -> Bool {
        let field = searchField()
        return field.exists && field.isHittable && homeRow(trip).exists && homeRow(trip).isHittable && !resultsCount().exists && app.keyboards.count == 0
    }

    /// Back out of whatever is open (a card, Results, the keyboard) by the buttons a person would tap, until Home is showing.
    private func goHome(_ trip: String = "Montana Loop") {
        for _ in 0..<8 {
            if atHome(trip) { return }
            let order = ["BackButton", "Back", "Cancel", "Close", "Clear text"]   // the trip page's back button has an identifier ("BackButton") and no label
            guard let nav = order.map({ app.buttons[$0] }).first(where: { $0.exists && $0.isHittable }) else { break }
            ev.note("going back with \(nav.label)")
            nav.tap()
            Thread.sleep(forTimeInterval: 0.7)
        }
        ev.note("goHome finished; at Home: \(atHome(trip))")
    }

    private func openTrip(_ name: String = "Montana Loop") {
        let row = homeRow(name)
        guard expect(row, "the \(name) row on Home") else { return }
        if !row.isHittable { dragSheetFull() }
        ev.shot("home")
        row.tap()
    }

    /// The system search field the shell hosts (a UISearchBar: a SearchField, "Search or plan a trip").
    private func searchField() -> XCUIElement {
        let byPrompt = app.searchFields["Search or plan a trip"]
        return byPrompt.exists ? byPrompt : app.searchFields.firstMatch
    }

    private func search(_ query: String) {
        let field = searchField()
        expect(field, "the search field")
        field.tap()
        ev.shot("search-focused")
        ev.hierarchy("search-focused")
        field.typeText(query)
        ev.shot("search-typed")
        let key = app.keyboards.buttons["Search"]
        if key.exists { key.tap() } else { field.typeText("\n") }
    }

    private func resultsCount() -> XCUIElement { app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "[0-9]+ Places?")).firstMatch }

    /// Launches the Montana world and searches the sample's own query (the sample's geocoder knows "Canyonlands", so the results come from the words). Returns
    /// "Montana Loop" when Results have a count of places, nil when they do not.
    private func launchAndSearch(_ flow: String) throws -> String? {
        try start(flow, .montana)
        search(Self.query)
        if resultsCount().waitForExistence(timeout: 20) { return "Montana Loop" }
        ev.shot("no-results"); ev.hierarchy("no-results")
        return nil
    }

    /// The first result row: the highest big button below the two chips (Window, Day) that is not one of the screen's own controls.
    private func firstResultRow() -> XCUIElement? {
        let found = app.firstResultRow()
        ev.note("result row candidates: " + found.candidates.prefix(6).map { "\"\($0.label)\" @y\(Int($0.frame.minY))" }.joined(separator: " | "))
        return found.element
    }

    // MARK: Flow 1: launch, Home, open the trip

    func testFlow1_LaunchHomeOpenTrip() throws {
        let t0 = Date()
        try start("flow1")
        ev.note("launch returned after \(String(format: "%.2f", Date().timeIntervalSince(t0)))s")
        openTrip()
        // The Day pane's title and the day strip.
        expect(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Day 1")).firstMatch, "Day 1 in the trip (the Day pane's title)")
        XCTAssertEqual(stopCount(1), 2, "the day strip says Day 1 has 2 stops")
        XCTAssertEqual(stopCount(2), 3, "the day strip says Day 2 has 3 stops")
        ev.shot("trip")
        // The first stop's row is below the half-height sheet: drag the sheet up and scroll to it.
        dragSheetFull()
        ev.shot("trip-sheet-full")
        let row = stopRow("Logan Pass")
        let reached = scrollSheet(until: row)
        ev.shot("trip-first-stop")
        ev.hierarchy("trip-first-stop")
        XCTAssertTrue(reached, "the first stop's row, Logan Pass, is in the timeline once the sheet is up and scrolled")
        ev.finish()
    }

    // MARK: Flow 2: search, results, back to Home

    func testFlow2_SearchResultsCancel() throws {
        guard let trip = try launchAndSearch("flow2") else { XCTFail("Results has a count of places for \"\(Self.query)\" in either world"); ev.finish(); return }
        let places = resultsCount()
        ev.note("results header: \(places.label)")
        ev.shot("results")
        ev.hierarchy("results")
        ev.controls("results")
        XCTAssertNotNil(firstResultRow(), "Results has at least one row")
        // Leave: the way a person does on the iPhone: clear the field (the x in it), then Cancel.
        let clear = app.buttons["Clear text"]
        if expect(clear, "Clear text in the field") { clear.tap() }
        ev.shot("after-clear")
        ev.hierarchy("after-clear")
        let cancel = app.buttons.matching(NSPredicate(format: "label IN %@ OR identifier == 'xmark'", ["Cancel", "Close", "Dismiss"])).firstMatch
        if expect(cancel, "Cancel (the x beside the field)") { cancel.tap() }
        ev.shot("after-cancel")
        XCTAssertEqual(app.keyboards.count, 0, "the keyboard is gone after Cancel: the search field has no focus")
        expect(homeRow(trip), "Home is back (the \(trip) row)")
        ev.finish()
    }

    // MARK: Flow 3: Add to Trip, find it in Day 2, Remove

    /// Opens the first result's card and adds the place to the Montana Loop's Day 2 through the card's Add to Trip menu. Returns the place's name.
    private func addFirstResultToDay2() -> String? {
        guard let firstRow = firstResultRow() else { ev.shot("no-result-row"); ev.hierarchy("no-result-row"); XCTFail("no result row to open"); return nil }
        let rowLabel = firstRow.label
        let placeName = rowLabel.components(separatedBy: ",").first?.trimmingCharacters(in: .whitespaces) ?? rowLabel
        ev.note("first result: \"\(rowLabel)\" -> place name \"\(placeName)\"")
        firstRow.tap()
        let add = app.buttons["Add to Trip"]
        expect(add, "Add to Trip on the place card")
        ev.shot("place-card")
        ev.hierarchy("place-card")
        add.tap()
        let trip = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Montana Loop")).firstMatch
        expect(trip, "Montana Loop in the Add to Trip menu")
        trip.tap()
        let day2 = app.buttons["Day 2"]
        expect(day2, "Day 2 in the menu")
        ev.shot("menu-day-2")
        day2.tap()
        Thread.sleep(forTimeInterval: 0.8)
        ev.shot("added")
        return placeName
    }

    /// Opens `stop`'s card from the trip's timeline of `day`, presses Remove and says whether the day's stop count fell from `before` by one.
    private func removeThroughCard(stop: String, day: Int, before: Int) {
        ensureForeground("opening Day \(day)")
        // The day's cell is tapped as a person would tap it. (This step used to skip the tap and the next drag sent the app Home; both were the rig's own
        // doing: `dragSheetFull` now leaves a full-height sheet alone, which is where the tap's scroll has put it.)
        if let cell = dayCell(day) { cell.tap() } else { XCTFail("no Day \(day) cell") }
        dragSheetFull()
        let row = stopRow(stop)
        scrollSheet(until: row)
        ev.shot("day-\(day)-\(stop.replacingOccurrences(of: " ", with: "-"))")
        guard expect(row, "the stop \"\(stop)\" in Day \(day)'s timeline") else { return }
        row.tap()
        // The stop's card ends with "Remove from Trip" (PlaceCardView.swift removeFromTripRow): a bordered destructive button below the card's modules, so the
        // sheet is scrolled to it. (Until 25 Dec the card had a "Remove" tile in its action row that did nothing; this flow looked for that.)
        let remove = app.buttons.matching(NSPredicate(format: "label == %@", "Remove from Trip")).firstMatch
        ev.shot("stop-card")
        // The card is lazy like the timeline: the button is not in the tree until the sheet has been scrolled to it, so scroll first and look after.
        let reached = scrollSheet(until: remove, maxSwipes: 14)
        ev.shot("stop-card-bottom")
        guard expect(remove, "Remove from Trip on \(stop)'s card, after scrolling to the card's end"), reached else { XCTFail("Remove from Trip is not reachable on \(stop)'s card"); return }
        remove.tap()
        Thread.sleep(forTimeInterval: 1.5)
        ev.shot("after-remove")
        ev.hierarchy("after-remove")
        // Remove goes back to the trip by itself (PlaceCardView.removeFromTrip: navigator.back). Only if the day strip is not showing is Back pressed.
        if dayStrip().isEmpty {
            ev.note("the day strip is not showing after Remove: pressing Back once")
            for name in ["BackButton", "Back"] where app.buttons[name].exists && app.buttons[name].isHittable { app.buttons[name].tap(); Thread.sleep(forTimeInterval: 0.8); break }
        }
        ev.shot("trip-after-remove")
        let after = stopCount(day)
        XCTAssertEqual(after, before - 1, "Remove from Trip took \(stop) out of Day \(day): the strip must say \(before - 1) stops (it says \(after.map(String.init) ?? "?"))")
        XCTAssertFalse(stopRow(stop).exists && stopRow(stop).isHittable, "\(stop) is gone from Day \(day)'s timeline")
    }

    /// Flow 3, first half: the card's Add to Trip puts the place into Day 2 (the strip counts it and the timeline shows it). Remove is `testFlow3r`.
    func testFlow3_AddToTrip() throws {
        continueAfterFailure = true
        try start("flow3", .montana)
        search(Self.query)
        XCTAssertTrue(resultsCount().waitForExistence(timeout: 20), "Results has a count of places")
        ev.shot("results")
        guard let placeName = addFirstResultToDay2() else { return }
        // The trip was NOT opened before the add (flow 3b does that): the seeded Day 2 has 3 stops (flow 1 reads them from the strip).
        goHome()
        openTrip()
        let day2 = stopCount(2)
        ev.note("Day 2's strip after the add: \(day2.map(String.init) ?? "none") stops (3 seeded)")
        XCTAssertEqual(day2, 4, "Add to Trip put \(placeName) into Day 2: the strip must say 4 stops (it had 3)")
        ev.shot("trip-after-add")
        ev.finish()
    }

    /// Flow 3, second half: a stop's card ends with Remove from Trip; pressing it must take the stop out of its day and return to the trip. Done on the seeded
    /// Logan Pass (Day 1, 2 stops) in a launch of its own, so it is short. (On 80ad3af3 this failed: the card's Remove tile had no action. Remove from Trip is wired
    /// on 32c3cd89: PlaceCardView.removeFromTrip calls BuildModel.removeStop and goes back.)
    func testFlow3r_RemoveFromTrip() throws {
        continueAfterFailure = true
        try start("flow3r", .montana)
        openTrip()
        guard let before = stopCount(1) else { ev.shot("no-day-strip"); XCTFail("no day strip"); return }
        ev.note("Day 1 has \(before) stops before Remove")
        removeThroughCard(stop: "Logan Pass", day: 1, before: before)
        ev.finish()
    }

    /// A diagnostic beside flow 3: the same Add to Trip, but with the trip opened BEFORE the add and opened again after, to tell "the add did nothing" from
    /// "the trip's model was already open and did not refresh". It only asserts the count.
    func testFlow3b_AddToTripAfterTheTripWasOpened() throws {
        continueAfterFailure = true
        try start("flow3b", .montana)
        openTrip()
        let before = stopCount(2)
        ev.note("Day 2 of Montana Loop has \(before.map(String.init) ?? "?") stops before the add (opened first)")
        goHome()
        search(Self.query)
        XCTAssertTrue(resultsCount().waitForExistence(timeout: 20), "Results has a count of places")
        guard let placeName = addFirstResultToDay2() else { return }
        goHome()
        openTrip()
        let after = stopCount(2)
        ev.note("Day 2 of Montana Loop has \(after.map(String.init) ?? "?") stops after adding \(placeName)")
        XCTAssertEqual(after, (before ?? 3) + 1, "with the trip opened before the add, Day 2 must say \((before ?? 3) + 1) stops after it (it says \(after.map(String.init) ?? "?"))")
        ev.finish()
    }
}
