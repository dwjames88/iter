import Foundation
import Testing
import IterCosts
import IterModel
@testable import IterFeatures

/// A day's flags as values (`DayPaneFlag`) and the one order they are shown in (DESIGN 2.5 Flags): every kind's place, stability within
/// a kind, nothing dropped, each kind's figures carried unchanged, and the shared words.
@Suite struct CostsDayFlagsTests {
    private static let denver = TimeZone(identifier: "America/Denver")!

    /// The day-start form: the lodge reached 9:00 AM, after the 8:00 AM day start (the Montana Loop's case), Jun 13, 2026.
    private static let noRest = DayPaneFlag.NoRest(freedAt: Date(timeIntervalSince1970: 1_781_362_800), freed: .arrival, against: .dayStart,
                                                   againstAt: Date(timeIntervalSince1970: 1_781_359_200), zone: denver)

    /// One flag of every kind, written out in DESIGN 2.5's order (independently of the code's ranks).
    private static let inDesignOrder: [DayPaneFlag] = [
        .doesNotFit,
        .noRest(noRest),
        .leavesBeforeDayStart(LocalTime(hour: 8, minute: 0)),
        .overDrivingLimit(minutes: 480),
        .noFuelStop(.measured(tenths: 3124), range: 290, unit: .miles, refill: .fuel),
        .arrivesAfterLatest(LocalTime(hour: 22, minute: 0)),
        .noPlaceToStay,
        .drivesEstimated(fuelRangeNotChecked: false),
        .fuelRangeNotChecked,
    ]

    @Test func everyPairComesInDesignsOrderWhicheverCameFirst() {
        let all = Self.inDesignOrder
        for i in all.indices {
            for j in all.indices where i < j {
                #expect(DayPaneFlag.ordered([all[j], all[i]]) == [all[i], all[j]], "\(all[i]) before \(all[j])")
                #expect(DayPaneFlag.ordered([all[i], all[j]]) == [all[i], all[j]])
            }
        }
    }

    @Test func allKindsAtOnceComeInDesignsOrder() {
        let scrambled = [5, 2, 8, 7, 0, 6, 3, 1, 4].map { Self.inDesignOrder[$0] }
        #expect(DayPaneFlag.ordered(scrambled) == Self.inDesignOrder)
        #expect(DayPaneFlag.ordered(Self.inDesignOrder.reversed()) == Self.inDesignOrder)
        // A bound takes the measured stretch's place: the rank is the kind's, whatever its figure.
        var withBound = Self.inDesignOrder
        withBound[4] = .noFuelStop(.atLeast(whole: 312), range: 290, unit: .miles, refill: .fuel)
        #expect(DayPaneFlag.ordered(withBound.reversed()) == withBound)
    }

    /// Two warnings of one kind (two stretches that run out on one day) keep the order they came in, wherever the others fall.
    @Test func twoFlagsOfOneKindKeepTheirOrder() {
        let later = DayPaneFlag.noFuelStop(.measured(tenths: 5012), range: 290, unit: .miles, refill: .fuel)
        let earlier = DayPaneFlag.noFuelStop(.atLeast(whole: 312), range: 290, unit: .miles, refill: .fuel)
        #expect(DayPaneFlag.ordered([later, .noPlaceToStay, earlier, .doesNotFit]) == [.doesNotFit, later, earlier, .noPlaceToStay])
        #expect(DayPaneFlag.ordered([earlier, later]) == [earlier, later])
    }

    /// The function is total: every flag in comes out once, with its figures, whatever the mix (duplicates included); none is added.
    @Test func nothingIsDroppedAddedOrChanged() {
        let mixed: [DayPaneFlag] = Self.inDesignOrder + [.noFuelStop(.atLeast(whole: 430), range: 429, unit: .kilometers, refill: .fuel), .doesNotFit]
            + Self.inDesignOrder
        let out = DayPaneFlag.ordered(mixed)
        #expect(out.count == mixed.count)
        for flag in Set(mixed) { #expect(out.filter { $0 == flag }.count == mixed.filter { $0 == flag }.count, "\(flag)") }
        #expect(DayPaneFlag.ordered([]).isEmpty)
    }

    /// A flag keeps the figures it was made with (No rest's five fields, each warning's), and ordering hands the same values back.
    @Test func aFlagKeepsTheFiguresItWasMadeWith() {
        let out = DayPaneFlag.ordered(Self.inDesignOrder.reversed())
        guard case .noRest(let rest) = out[1] else { Issue.record("No rest is second: \(out)"); return }
        #expect(rest.freedAt == Self.noRest.freedAt && rest.freed == .arrival && rest.against == .dayStart
                && rest.againstAt == Self.noRest.againstAt && rest.zone == Self.denver)
        guard case .leavesBeforeDayStart(let start) = out[2], case .overDrivingLimit(let minutes) = out[3],
              case .noFuelStop(let length, let range, let unit, let refill) = out[4], case .arrivesAfterLatest(let latest) = out[5] else {
            Issue.record("the warnings in order: \(out)")
            return
        }
        #expect(start == LocalTime(hour: 8, minute: 0) && minutes == 480 && latest == LocalTime(hour: 22, minute: 0))
        #expect(length == .measured(tenths: 3124) && range == 290 && unit == .miles && refill == .fuel)
        let bound = DayPaneFlag.noFuelStop(.atLeast(whole: 312), range: 290, unit: .miles, refill: .fuel)
        guard case .noFuelStop(.atLeast(let whole), 290, .miles, .fuel) = DayPaneFlag.ordered([bound, .doesNotFit])[1] else {
            Issue.record("the bound comes back as a bound")
            return
        }
        #expect(whole == 312 && DayPaneFlag.StretchLength.atLeast(whole: 312) != .measured(tenths: 3120))
        // An electric trip's warning carries its energy through the order, at the same rank as a fuel one.
        let charge = DayPaneFlag.noFuelStop(.measured(tenths: 3124), range: 290, unit: .miles, refill: .charge)
        #expect(DayPaneFlag.ordered([.noPlaceToStay, charge, .doesNotFit]) == [.doesNotFit, charge, .noPlaceToStay])
        #expect(charge != .noFuelStop(.measured(tenths: 3124), range: 290, unit: .miles, refill: .fuel))
        let notChecked = DayPaneFlag.drivesEstimated(fuelRangeNotChecked: true)
        #expect(DayPaneFlag.ordered([notChecked, .doesNotFit]) == [.doesNotFit, notChecked])
        #expect(notChecked != .drivesEstimated(fuelRangeNotChecked: false))
    }

    /// Which argument of `forDay` each kind may come in (its debug checks use this): the scheduler's five in the schedule's, No fuel
    /// stop in the range warnings, No place to stay in the costs', Drives estimated in the costs' or the range warnings', Fuel range
    /// not checked in the range warnings only.
    @Test func eachKindComesInItsOwnArguments() {
        let allowed = Self.inDesignOrder.map { flag in DayPaneFlag.Source.allCases.filter { flag.comes(in: $0) } }
        #expect(allowed == [[.schedule], [.schedule], [.schedule], [.schedule], [.fuelRange], [.schedule], [.costs], [.fuelRange, .costs],
                           [.fuelRange]])
    }

    @Test func theRoleFollowsTheKind() {
        let roles = Self.inDesignOrder.map(\.role)
        #expect(roles == [.danger, .danger, .warning, .warning, .warning, .warning, .warning, .note, .note])
    }

    /// The costs' two flags come out as values: Canyon Country's Thursday has no place to stay and estimated drives (2.5 acceptance 10).
    @Test @MainActor func theCostsFlagsAreValues() {
        let canyon = CostsPreviewData.canyonCountryCosts()
        let now = canyon.now
        let model = TripCostsModel(tripID: canyon.basis.trip.id, store: InMemoryCostsStore(now: { now }), regional: .seeded([]),
                                   now: { now }, timeZone: CostsModelFixture.zone, locale: CostsModelFixture.locale, unit: .miles)
        model.update(canyon.basis)
        let thursday = model.days[2]
        #expect(thursday.flags == [.noPlaceToStay, .drivesEstimated(fuelRangeNotChecked: false)])
        #expect(DayPaneFlag.ordered(thursday.flags) == thursday.flags)
        #expect(model.days.map { $0.flags.contains(.noPlaceToStay) } == [false, false, true, false])
    }

    /// The pane's one call: the fuel range warning is ordered INSIDE the list (after Over 8 h of driving, before Arrives after), never
    /// appended after the costs' flags; the schedule's flags may come in any order.
    @Test @MainActor func aDaysFlagsComeFromOneCallWithTheRangeWarningInside() {
        let canyon = CostsPreviewData.canyonCountryCosts()
        let now = canyon.now
        let model = TripCostsModel(tripID: canyon.basis.trip.id, store: InMemoryCostsStore(now: { now }), regional: .seeded([]),
                                   now: { now }, timeZone: CostsModelFixture.zone, locale: CostsModelFixture.locale, unit: .miles)
        model.update(canyon.basis)
        var thursday = canyon.thursday
        thursday.flags = [.arrivesAfterLatest(LocalTime(hour: 22, minute: 0)), .overDrivingLimit(minutes: 480), .noRest(Self.noRest)]
        let range = DayPaneFlag.noFuelStop(.measured(tenths: 3124), range: 290, unit: .miles, refill: .fuel)
        #expect(DayPaneFlag.forDay(thursday, model.days[2], fuelRange: [range])
                == [.noRest(Self.noRest), .overDrivingLimit(minutes: 480), range, .arrivesAfterLatest(LocalTime(hour: 22, minute: 0)),
                    .noPlaceToStay, .drivesEstimated(fuelRangeNotChecked: false)])
        #expect(DayPaneFlag.forDay(canyon.thursday, model.days[2], fuelRange: [])
                == [.noPlaceToStay, .drivesEstimated(fuelRangeNotChecked: false)])
    }

    /// One Drives estimated note a day, whichever arguments carry it: "fuel range not checked" when the range check says so, plain
    /// otherwise; never two notes.
    @Test @MainActor func aDayHasOneDrivesEstimatedNote() {
        let canyon = CostsPreviewData.canyonCountryCosts()
        let now = canyon.now
        let model = TripCostsModel(tripID: canyon.basis.trip.id, store: InMemoryCostsStore(now: { now }), regional: .seeded([]),
                                   now: { now }, timeZone: CostsModelFixture.zone, locale: CostsModelFixture.locale, unit: .miles)
        model.update(canyon.basis)
        let thursday = model.days[2], notChecked = DayPaneFlag.drivesEstimated(fuelRangeNotChecked: true)
        #expect(DayPaneFlag.forDay(canyon.thursday, thursday, fuelRange: [notChecked]) == [.noPlaceToStay, notChecked])
        let range = DayPaneFlag.noFuelStop(.measured(tenths: 3124), range: 290, unit: .miles, refill: .fuel)
        #expect(DayPaneFlag.forDay(canyon.thursday, thursday, fuelRange: [notChecked, range, notChecked])
                == [range, .noPlaceToStay, notChecked])
        #expect(DayPaneFlag.forDay(canyon.thursday, thursday, fuelRange: [.drivesEstimated(fuelRangeNotChecked: false)])
                == [.noPlaceToStay, .drivesEstimated(fuelRangeNotChecked: false)])
    }

    /// A later day of a stretch the range check could not vouch for, whose own drives are all measured, reads "Fuel range not checked
    /// · an earlier drive is estimated", never "Drives estimated"; a day whose own drives are estimated keeps
    /// "Drives estimated · fuel range not checked" whichever form the check sends. One note line a day either way.
    @Test @MainActor func aMeasuredDayInAnUncheckedStretchSaysAnEarlierDriveIsEstimated() {
        let canyon = CostsPreviewData.canyonCountryCosts()
        let now = canyon.now
        let model = TripCostsModel(tripID: canyon.basis.trip.id, store: InMemoryCostsStore(now: { now }), regional: .seeded([]),
                                   now: { now }, timeZone: CostsModelFixture.zone, locale: CostsModelFixture.locale, unit: .miles)
        model.update(canyon.basis)
        let estimated = model.days[2], notChecked = DayPaneFlag.drivesEstimated(fuelRangeNotChecked: true)
        var measured = estimated
        measured.drivesEstimated = false
        #expect(measured.flags == [.noPlaceToStay])
        #expect(DayPaneFlag.forDay(canyon.thursday, measured, fuelRange: [.fuelRangeNotChecked]) == [.noPlaceToStay, .fuelRangeNotChecked])
        // The range check's older form on a measured day comes out as the true sentence.
        #expect(DayPaneFlag.forDay(canyon.thursday, measured, fuelRange: [notChecked]) == [.noPlaceToStay, .fuelRangeNotChecked])
        let range = DayPaneFlag.noFuelStop(.measured(tenths: 3124), range: 290, unit: .miles, refill: .fuel)
        #expect(DayPaneFlag.forDay(canyon.thursday, measured, fuelRange: [.fuelRangeNotChecked, range, .fuelRangeNotChecked])
                == [range, .noPlaceToStay, .fuelRangeNotChecked])
        #expect(DayPaneFlag.forDay(canyon.thursday, measured, fuelRange: []) == [.noPlaceToStay])
        // Own drives estimated: the estimated form wins, whichever form or both the check hands.
        #expect(DayPaneFlag.forDay(canyon.thursday, estimated, fuelRange: [.fuelRangeNotChecked]) == [.noPlaceToStay, notChecked])
        #expect(DayPaneFlag.forDay(canyon.thursday, estimated, fuelRange: [.fuelRangeNotChecked, notChecked]) == [.noPlaceToStay, notChecked])
        // Alone, the order folds nothing: the notes take their ranks, Drives estimated first.
        #expect(DayPaneFlag.ordered([.fuelRangeNotChecked, notChecked]) == [notChecked, .fuelRangeNotChecked])
    }

    /// The shared words take pieces the view formatted; DESIGN 2.5's examples come out word for word.
    @Test func theWordsAreDesigns() {
        #expect(CostsWords.noRestLine(freed: .arrival, at: "9:00 AM", against: .dayStart, at: "8:00 AM")
                == "Arrives 9:00 AM, after the 8:00 AM day start")
        #expect(CostsWords.noRestLine(freed: .arrival, at: "9:00 AM", against: .leaveBy, at: "8:34 AM")
                == "Arrives 9:00 AM, after the 8:34 AM leave-by")
        #expect(CostsWords.noRestLine(freed: .departure, at: "11:10 PM Sat", against: .leaveBy, at: "10:18 PM Sat")
                == "Leaves 11:10 PM Sat, after the 10:18 PM Sat leave-by")
        #expect(CostsWords.noRestLine(freed: .arrival, at: "12:30 AM", against: .leaveBy, at: "11:50 PM Sat")
                == "Arrives 12:30 AM, after the 11:50 PM Sat leave-by")
        #expect(CostsWords.leavesBefore("8:00 AM") == "Leaves before 8:00 AM")
        #expect(CostsWords.overDriving("8 h") == "Over 8 h of driving")
        #expect(CostsWords.overDriving("8 hours") == "Over 8 hours of driving")
        #expect(CostsWords.arrivesAfter("10:00 PM") == "Arrives after 10:00 PM")
        #expect([CostsWords.doesNotFit, CostsWords.noRest, CostsWords.noPlaceToStay] == ["Does not fit", "No rest", "No place to stay"])
        #expect(CostsWords.flagSpoken(CostsWords.noRest, "Arrives 9:00 AM, after the 8:00 AM day start")
                == "No rest, Arrives 9:00 AM, after the 8:00 AM day start")
        #expect(CostsWords.flagSpoken(CostsWords.doesNotFit, nil) == "Does not fit")
        #expect(CostsWords.noFuelStop(measured: "312.4 mi", range: "290 mi") == "No fuel stop for 312.4 mi · range about 290 mi")
        #expect(CostsWords.noFuelStop(atLeast: "312 mi", range: "290 mi") == "No fuel stop for at least 312 mi · range about 290 mi")
        #expect(CostsWords.noFuelStopSpoken(measured: "312.4 miles", range: "290 miles")
                == "No fuel stop for 312.4 miles, range about 290 miles")
        #expect(CostsWords.noFuelStopSpoken(atLeast: "312 miles", range: "290 miles")
                == "No fuel stop for at least 312 miles, range about 290 miles")
        #expect(CostsWords.noChargingStop(measured: "312.4 mi", range: "290 mi") == "No charging stop for 312.4 mi · range about 290 mi")
        #expect(CostsWords.noChargingStop(atLeast: "312 mi", range: "290 mi")
                == "No charging stop for at least 312 mi · range about 290 mi")
        #expect(CostsWords.noChargingStopSpoken(measured: "312.4 miles", range: "290 miles")
                == "No charging stop for 312.4 miles, range about 290 miles")
        #expect(CostsWords.noChargingStopSpoken(atLeast: "312 miles", range: "290 miles")
                == "No charging stop for at least 312 miles, range about 290 miles")
        #expect(CostsWords.drivesEstimatedNote(fuelRangeNotChecked: false) == "Drives estimated")
        #expect(CostsWords.drivesEstimatedNote(fuelRangeNotChecked: true) == "Drives estimated · fuel range not checked")
        #expect(CostsWords.drivesEstimatedNoteSpoken(fuelRangeNotChecked: false) == "Drives estimated")
        #expect(CostsWords.drivesEstimatedNoteSpoken(fuelRangeNotChecked: true) == "Drives estimated, fuel range not checked")
        #expect(CostsWords.fuelRangeNotCheckedNote == "Fuel range not checked · an earlier drive is estimated")
        #expect(CostsWords.fuelRangeNotCheckedNoteSpoken == "Fuel range not checked, an earlier drive is estimated")
    }
}
