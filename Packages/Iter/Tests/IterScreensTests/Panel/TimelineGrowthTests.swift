import Foundation
import SwiftUI
import Testing
import IterConditions
import IterModel
import IterSources
@testable import IterFeatures
@testable import IterScreens
#if os(iOS)
import Observation
import UIKit
#endif

/// The trip page while the iPhone's sheet is dragged up from medium (and down to it again): the page's height changes a few points at a time, and each step's layout is run to
/// its end before the next, as the sheet's pan handler does (`layoutBelowIfNeeded`). A step that takes more than `limit` seconds (100 s; `ITER_GROWTH_LIMIT` sets it) ends the run with
/// a `LAYOUT-HANG` line (`LayoutWatchdog`): a layout pass that does not end cannot be interrupted from the thread that runs it.
///
/// WHAT THIS DOES NOT DO: it does not reproduce the freeze it was written for. Canyon Country's Day 1 in the real app (Release, iPhone 17 Pro, iOS 26.5, a finger on the sheet's
/// grabber) blocked the main thread for 30 s and more; in this host, which has no finger, no real sheet interaction and no live map or forecast traffic, the same page with its
/// rows in a `LazyVStack` laid out in 0.2 s at the slowest step on that simulator, one point at a time (one run of the whole suite stopped once, at an 8 s limit, on a machine under load,
/// and did not again). The regression test for the freeze is the rig's flow 8b and 8d by real input. This suite is a cheap guard of the class: every day of both sample trips
/// and a day of fourteen stops, laid out while the height changes, and the Mac's `DayPage`, each under a time limit so a hang is a failure and not a stuck run.
@MainActor @Suite("Trip page: the sheet grows under a finger", .serialized) struct TimelineGrowthTests {
    /// A step of a normal drag takes a few hundredths of a second: this is generous, so a machine under load cannot fail the suite, and a layout that does not end still does.
    static let limit: TimeInterval = Double(ProcessInfo.processInfo.environment["ITER_GROWTH_LIMIT"] ?? "") ?? 100
    static let width: CGFloat = 402

    /// The heights the iPhone's sheet has at 402 pt: medium, and large.
    static let medium: CGFloat = 437
    static let large: CGFloat = 850

    /// Every day of both sample trips.
    nonisolated static let days: [Day] = [Day(.canyonCountry, 0), Day(.canyonCountry, 1), Day(.canyonCountry, 2), Day(.canyonCountry, 3), Day(.montanaLoop, 0), Day(.montanaLoop, 1),
                                          Day(.crowdedDay, 0)]
    /// The days the first layout is priced on: those, and the first day of a trip of sixty days.
    nonisolated static let pricedDays: [Day] = days + [Day(.longTrip, 0)]

    /// The fixtures of the run, kept so no container goes while a host still draws from it.
    private static var keep: [Any] = []

    enum Sample: String, Sendable {
        case canyonCountry = "Canyon Country", montanaLoop = "Montana Loop"
        /// One day with fourteen stops.
        case crowdedDay = "Crowded day (14 stops)"
        /// Sixty days of three stops: 180 stops.
        case longTrip = "Long trip (60 days, 180 stops)"
    }

    struct Day: Sendable, CustomTestStringConvertible {
        let sample: Sample
        let index: Int
        init(_ sample: Sample, _ index: Int) { self.sample = sample; self.index = index }
        var testDescription: String { "\(sample.rawValue), day \(index + 1)" }
    }

    // MARK: What is laid out

    /// A measurement line, written at once: a run that is stopped from outside loses what a buffered `print` still holds.
    private static func say(_ line: String) {
        FileHandle.standardError.write(Data((line + "\n").utf8))
        print(line)
        fflush(stdout)
    }

    /// A trip of `days` days with `perDay` stops each, in the fixture's library, along a line of small steps (short drives); opened on `day` with every drive answered.
    private static func synthetic(_ f: PanelFixture, name: String, days: Int, perDay: Int, day: Int) async -> (id: UUID, model: BuildModel)? {
        let library = f.container.library
        let record = library.trips.create(name: name, startDay: TimelineMontana.firstDay, dayCount: days)
        var n = 0
        for d in 0..<days {
            for _ in 0..<perDay {
                let place = library.places.createUserSpot(name: "Stop \(n + 1)", coordinate: Coordinate(latitude: 38.0 + Double(n) * 0.012, longitude: -109.5 + Double(n % 7) * 0.01),
                                                          timeZoneIdentifier: "America/Denver").value()
                _ = library.trips.addStop(place, to: record, day: d, session: .goldenMorning)
                n += 1
            }
        }
        let model = BuildModel(tripID: record.id, library: library, conditions: StoreConditions(f.container.conditions), packs: f.container.conditionsService,
                               routing: TimelineLive.MontanaRouter(known: [:]), now: f.container.now, legStore: nil, isSampleData: true)
        f.models.builds[record.id] = model
        _ = f.models.buildModel(for: record.id)
        model.selectDay(day)
        let started = Date()
        model.open()
        // Every drive answered; the wait is a bound on a slow plan, not what the test waits for.
        let done = await PanelFixture.wait(.seconds(120)) { !model.rows.isEmpty && model.rows.filter { $0.day == day }.allSatisfy { $0.drive.map { $0.state == .ready } ?? true } }
        Self.say("TIMELINE-PREP \(name), day \(day + 1): \(model.rows.count) rows, opened in \(String(format: "%.2f", Date().timeIntervalSince(started))) s, done \(done)")
        return done ? (record.id, model) : nil
    }

    /// A run can be narrowed from the environment (`ITER_GROWTH_DAY`: part of a day's name, `ITER_GROWTH_TEST`: part of a test's name); with neither set every test runs every day.
    private static func wants(_ day: Day, _ test: String = #function) -> Bool {
        let env = ProcessInfo.processInfo.environment
        if let d = env["ITER_GROWTH_DAY"], !d.isEmpty, !day.testDescription.contains(d) { return false }
        if let t = env["ITER_GROWTH_TEST"], !t.isEmpty, !test.contains(t) { return false }
        return true
    }

    private func page(_ models: PanelModels) -> some View {
        PanelRoot(models: models, presentation: .sheet, showsBars: true, closesTrip: false)
    }

    /// The sample trip opened on `day` (its rows, drives and forecasts in), with the navigator on its page at the medium detent.
    private func prepare(_ day: Day) async throws -> (models: PanelModels, id: UUID)? {
        switch day.sample {
        case .canyonCountry:
            let f = try PanelFixture()
            Self.keep.append(f)
            guard let trip = f.canyonCountry else { Issue.record("no Canyon Country"); return nil }
            let model = f.models.buildModel(for: trip.id)
            model.open()
            let done = await PanelFixture.wait(.seconds(60)) {
                !model.rows.isEmpty && !model.isLoadingDrives && model.conditionsProgress.isComplete && model.rows.allSatisfy { $0.drive.map { $0.state == .ready } ?? true }
            }
            guard done else { Issue.record("Canyon Country did not settle"); return nil }
            #expect(model.dayFacts.contains { $0.dayIndex == day.index })
            model.selectDay(day.index)
            f.navigator.apply(.trip, detent: .medium, tripID: trip.id)
            return (f.models, trip.id)
        case .montanaLoop:
            let m = try await TimelineLive.montanaSeeded(day: day.index)
            m.models.navigator.apply(.trip, detent: .medium, tripID: m.id)
            return (m.models, m.id)
        case .crowdedDay, .longTrip:
            let f = try PanelFixture()
            Self.keep.append(f)
            let (days, perDay) = day.sample == .crowdedDay ? (1, 14) : (60, 3)
            guard let opened = await Self.synthetic(f, name: day.sample.rawValue, days: days, perDay: perDay, day: day.index) else { Issue.record("\(day.sample.rawValue) did not open"); return nil }
            f.navigator.apply(.trip, detent: .medium, tripID: opened.id)
            return (f.models, opened.id)
        }
    }


    /// `day`'s page, `width` wide, laid out at `from` and then taken to `to` in `step`-point steps over the prepared models; the slowest step, in seconds, and the number of steps.
    private func sweep(_ day: Day, _ models: PanelModels, _ id: UUID, width: CGFloat = TimelineGrowthTests.width, from: CGFloat, to: CGFloat, step: CGFloat, pause: Duration = .zero,
                       content: (PanelModels, UUID) -> AnyView) async throws -> (slowest: TimeInterval, steps: Int) {
        let watchdog = LayoutWatchdog(limit: Self.limit)
        let host = GrowingHost(content(models, id), width: width, height: from, watchdog: watchdog)
        defer { host.close() }
        // The page has been at its first height for a while before a finger touches it: its rows are made and their effects have run.
        for _ in 0..<5 {
            host.layout("\(day.testDescription) settling at \(Int(from)) pt")
            try await Task.sleep(for: .milliseconds(100))
        }
        var slowest = 0.0, steps = 0
        var h = from
        let direction: CGFloat = to >= from ? 1 : -1
        while (to - h) * direction > 0.5 {
            h += step * direction
            slowest = max(slowest, host.grow(to: h, "\(day.testDescription), \(Int(from)) to \(Int(to)) pt, \(width) wide"))
            steps += 1
            if pause > .zero { try await Task.sleep(for: pause) }
        }
        Self.say("TIMELINE-GROWTH \(day.testDescription), \(Int(width)) wide, \(Int(from)) to \(Int(to)): first layout \(String(format: "%.3f", host.firstLayout)) s, \(steps) steps of \(step) pt, slowest \(String(format: "%.3f", slowest)) s")
        return (slowest, steps)
    }

    private func tripPage(_ models: PanelModels, _ id: UUID) -> AnyView { AnyView(page(models)) }
    private func dayPage(_ models: PanelModels, _ id: UUID) -> AnyView { AnyView(DayPage(models: models, tripID: id)) }

    // MARK: The page, its height changed in steps

    /// Every way the page's height changes that a person can cause, one sweep after the other over one opened trip (opening it is most of the time): up and down in tens of
    /// points, up with the run loop turning between the steps, past the end of the content and back, one point at a time over every height from just under medium to just over
    /// large, the Mac's `DayPage` at the content column's width, and (on the phone) the page inside the shell's `NavigationStack`.
    @Test(arguments: TimelineGrowthTests.days) func aDayStaysAliveWhileItsPageChangesHeight(_ day: Day) async throws {
        guard Self.wants(day) else { return }
        guard let (models, id) = try await prepare(day) else { return }
        var slowest = 0.0
        func check(_ r: (slowest: TimeInterval, steps: Int), _ least: Int, _ what: String) {
            #expect(r.steps >= least, "\(what): \(r.steps) steps")
            #expect(r.slowest < Self.limit, "\(what): slowest step \(r.slowest) s")
            slowest = max(slowest, r.slowest)
        }
        check(try await sweep(day, models, id, from: Self.medium, to: Self.large, step: 10, content: tripPage), 20, "medium to large")
        check(try await sweep(day, models, id, from: Self.large, to: Self.medium, step: 10, content: tripPage), 20, "large to medium")
        check(try await sweep(day, models, id, from: Self.medium, to: Self.large, step: 6, pause: .milliseconds(16), content: tripPage), 40, "medium to large, the run loop turning")
        check(try await sweep(day, models, id, from: Self.medium, to: 2400, step: 40, content: tripPage), 40, "past the end of the content")
        check(try await sweep(day, models, id, from: 2400, to: Self.medium, step: 40, content: tripPage), 40, "back from past the end")
        check(try await sweep(day, models, id, from: Self.medium - 57, to: Self.large + 50, step: 1, content: tripPage), 500, "one point at a time")
        check(try await sweep(day, models, id, width: 380, from: 300, to: 1400, step: 20, content: dayPage), 50, "the day page, taller")
        check(try await sweep(day, models, id, width: 380, from: 1400, to: 300, step: 20, content: dayPage), 50, "the day page, shorter")
        // Laid out once at the large height from cold, as a sheet that opens that tall (an iPad's, a taller phone's): no steps at all.
        for height in [Self.large - 3, Self.large, Self.large + 24] {
            let host = GrowingHost(tripPage(models, id), width: Self.width, height: height, watchdog: LayoutWatchdog(limit: Self.limit))
            defer { host.close() }
            #expect(host.firstLayout < Self.limit, "cold at \(Int(height)) pt: \(host.firstLayout) s")
        }
        #if os(iOS)
        check(try await sweep(day, models, id, from: Self.medium, to: Self.large, step: 10, pause: .milliseconds(16), content: shellPage), 20, "in the shell, medium to large")
        check(try await sweep(day, models, id, from: Self.medium - 57, to: Self.large + 50, step: 1, content: shellPage), 500, "in the shell, one point at a time")
        check(try await sweep(day, models, id, from: Self.large, to: Self.medium, step: 10, pause: .milliseconds(16), content: shellPage), 20, "in the shell, large to medium")
        #endif
        Self.say("TIMELINE-GUARD \(day.testDescription): every sweep ended, slowest step \(String(format: "%.3f", slowest)) s")
    }

    /// What the first layout of the page costs (the host being made, the page drawn once at medium) for each kind of trip, so a change of the rows' stack can be priced:
    /// `TIMELINE-COST` lines, no expectation beyond the limit.
    @Test(arguments: TimelineGrowthTests.pricedDays) func theFirstLayoutOfThePageCostsLessThanTheLimit(_ day: Day) async throws {
        guard Self.wants(day) else { return }
        guard let (models, id) = try await prepare(day) else { return }
        var firsts: [TimeInterval] = []
        for _ in 0..<3 {
            let host = GrowingHost(tripPage(models, id), width: Self.width, height: Self.medium, watchdog: LayoutWatchdog(limit: Self.limit))
            firsts.append(host.firstLayout)
            host.close()
            try await Task.sleep(for: .milliseconds(100))
        }
        Self.say("TIMELINE-COST \(day.testDescription): first layout at \(Int(Self.medium)) pt, three hosts: " + firsts.map { String(format: "%.3f", $0) }.joined(separator: ", ") + " s")
        #expect((firsts.min() ?? 0) < Self.limit)
    }


    #if os(iOS)
    // MARK: The shell's arrangement: the page pushed on a `NavigationStack`, in a sheet

    /// The page as the shell draws it: a `NavigationStack` whose pushed page is the trip's `PanelRoot` with the system's bar (`PanelPage`, iOS/Sources/Shell2/PanelStack.swift).
    private struct ShellPage: View {
        let models: PanelModels
        let trip: UUID
        @State private var path: [PanelRoute]

        init(models: PanelModels, trip: UUID) {
            self.models = models
            self.trip = trip
            _path = State(initialValue: [.trip(trip)])
        }

        var body: some View {
            NavigationStack(path: $path) {
                PanelRoot(models: models, level: nil, showsSearchRow: false, showsBars: false)
                    .navigationDestination(for: PanelRoute.self) { route in
                        PanelRoot(models: models, level: route, showsSearchRow: false, showsBars: false)
                            .navigationBarTitleDisplayMode(.inline)
                            .navigationTitle(models.levelTitle(for: route) ?? models.barTitle(for: route, detent: models.navigator.detent) ?? "")
                            .toolbar { ToolbarItemGroup(placement: .topBarTrailing) { Menu { Button("Trip Settings") {} } label: { Label("More", systemImage: "ellipsis") } } }
                    }
            }
        }
    }

    private func shellPage(_ models: PanelModels, _ id: UUID) -> AnyView { AnyView(ShellPage(models: models, trip: id)) }
    // MARK: A real sheet, taken from detent to detent

    @Observable @MainActor final class DetentBox { var detent: PresentationDetent = .medium }

    private struct SheetRig: View {
        let box: DetentBox
        let content: AnyView
        var body: some View {
            Color(uiColor: .systemBackground)
                .sheet(isPresented: .constant(true)) {
                    content
                        .presentationDetents([.height(76), .medium, .large], selection: Binding(get: { box.detent }, set: { box.detent = $0 }))
                        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
                        .interactiveDismissDisabled()
                }
        }
    }

    /// The system sheet with the shell's detents, moved medium to large and back by its selection (the sheet animates through every height between), with the run loop
    /// turning, under the watchdog. A drag of a finger is not made: the sheet's own animation is.
    @Test(arguments: TimelineGrowthTests.days) func aSheetMovedBetweenDetentsStaysAlive(_ day: Day) async throws {
        guard Self.wants(day) else { return }
        guard let (models, id) = try await prepare(day) else { return }
        let box = DetentBox()
        let controller = UIHostingController(rootView: SheetRig(box: box, content: shellPage(models, id)))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: Self.width, height: 874))
        window.rootViewController = controller
        window.isHidden = false
        defer { window.isHidden = true }
        let watchdog = LayoutWatchdog(limit: Self.limit + 4)
        try await Task.sleep(for: .seconds(2))
        guard controller.presentedViewController != nil else { Issue.record("the sheet did not present in this host (\(day.testDescription))"); return }
        for target in [PresentationDetent.large, .medium, .large, .medium] {
            watchdog.begin("\(day.testDescription): the sheet moving to \(target)")
            box.detent = target
            try await Task.sleep(for: .seconds(1.2))
            watchdog.end()
        }
    }
    #endif
}
