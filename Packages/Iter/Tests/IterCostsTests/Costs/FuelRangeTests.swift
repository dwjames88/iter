import Foundation
import Testing
import IterModel
import IterPlan
import IterCosts

/// The fuel range check (DESIGN 6.7, R12-1) on the Montana sample through the real adapter. Legs 0 to 4 are 175.0, 58.4, 89.6, 105.3 and 72.9 mi
/// (281.6, 94.0, 144.2, 169.5 and 117.3 km), driven on days 0, 0, 1, 1, 1, and leg n ends at stop n: Logan Pass, Whitefish (the lodging),
/// Libby, Sandpoint, Spokane. Every figure is traced by hand.
@Suite struct CostsFuelRangeTests {
    let en = Locale(identifier: "en_US")
    /// The fixture's Camry (32 combined, 39 highway) with the 15.8 gal tank of the front-wheel-drive 2023 car: 6.7's illustration, 15.8 × 32 ×
    /// 0.85 = 429.76 mi, "about 429 mi", at the 15% reserve the check starts at.
    let camry158 = Vehicle(name: "Camry", kind: .gas, cityMPG: 28, highwayMPG: 39, combinedMPG: 32, tankGallons: 15.8)

    func check(_ trip: MontanaTrip, _ vehicle: Vehicle?, reserve: Int? = 15, fuelAt stops: [Int] = [], unit: DistanceUnit = .miles,
               mpgBasis: FuelSettings.MPGBasis = .combined, pending: Set<UUID> = [], stayAt: Int = 1) -> FuelRangeCheck {
        trip.inputs(vehicle: vehicle, pending: pending, stayAt: stayAt, mpgBasis: mpgBasis)
            .fuelRange(reservePercent: reserve, fuelStops: Set(stops.map { trip.stops[$0].id }), unit: unit)
    }

    /// A stretch of `trip`, its ends by stop number: measured `tenths`, or `atLeast` a whole figure; `runsOut` is the leg and the day.
    func stretch(_ trip: MontanaTrip, _ legs: ClosedRange<Int>, from: Int? = nil, to: Int? = nil, tenths: Int? = nil, atLeast: Int? = nil,
                 runsOut: (leg: Int, day: Int)? = nil) -> FuelRange.Stretch {
        let length = tenths.map { FuelRange.Length.measured(tenths: $0) } ?? .atLeast(whole: atLeast ?? -1)
        return FuelRange.Stretch(legs: legs, from: from.map { trip.stops[$0].id }, to: to.map { trip.stops[$0].id }, length: length,
                                 runsOutOnLeg: runsOut?.leg, runsOutOnDay: runsOut?.day)
    }

    func checked(_ range: Int, _ stretches: [FuelRange.Stretch], unit: DistanceUnit = .miles, notChecked: [Int] = []) -> FuelRangeCheck {
        .checked(FuelRange(unit: unit, range: range, stretches: stretches, notCheckedDays: notChecked))
    }

    /// The figures of each of `day`'s warnings, in trip order: "501.2 / 429" for a measured stretch (its tenths), "≥ 427 / 353" for a lower
    /// bound (whole), then the shown range. The core holds figures only; the words are the Day pane's (the flags' templates).
    func warnings(_ check: FuelRangeCheck, onDay day: Int) -> [String] {
        guard case .checked(let range) = check else { return [] }
        return check.warnings(onDay: day).compactMap { stretch -> String? in
            switch stretch.length {
            case .measured(let tenths): "\(tenths / 10).\(tenths % 10) / \(range.range)"
            case .atLeast(let whole): "≥ \(whole) / \(range.range)"
            }
        }
    }

    /// The fixture's electric vehicle with a range figure.
    func ev(range miles: Int) -> Vehicle {
        var car = testEV
        car.rangeMiles = miles
        return car
    }

    func shownRange(_ check: FuelRangeCheck) -> Int? {
        guard case .checked(let range) = check else { return nil }
        return range.range
    }

    /// 6.7: "a night does not refill the tank". Neither day alone (233.4 and 267.8 mi) is longer than about 429 mi; the stretch across the night at
    /// Whitefish, 501.2 mi, is, during the drive into Spokane on day 1, whose pane alone carries the warning.
    @Test func aStretchAcrossANightHasNoRefillOvernight() {
        let montana = MontanaTrip()
        #expect(montana.inputs(vehicle: camry158).summary.days.map(\.tenthsOfMiles) == [2334, 2678] as [Int?])
        let result = check(montana, camry158)
        #expect(result == checked(429, [stretch(montana, 0...4, tenths: 5012, runsOut: (leg: 4, day: 1))]))
        #expect(warnings(result, onDay: 0).isEmpty)
        #expect(warnings(result, onDay: 1) == ["501.2 / 429"])
        // A drive made the evening before is the earlier day's: at a 50% reserve (about 252 mi) the range runs out on the drive into Libby, made on
        // the evening of day 0. One warning for the stretch, on that day, and none on day 1, where the stretch goes on.
        let evening = MontanaTrip(overnight: .waypoint, transfer: .eveningBefore)
        let late = check(evening, camry158, reserve: 50)
        #expect(late == checked(252, [stretch(evening, 0...4, tenths: 5012, runsOut: (leg: 2, day: 0))]))
        #expect(warnings(late, onDay: 0) == ["501.2 / 252"])
        #expect(warnings(late, onDay: 1).isEmpty)
    }

    /// 6.7: "a stretch that ends exactly at the range raises none", the range as shown (R13-2): 15.4 gal × 21 mpg is
    /// 323.4 mi, "about 323 mi". The 323.0 mi to a Fuel stop at Libby raise nothing; 323.1 mi warn, though they are within 323.4.
    @Test func aStretchThatEndsExactlyAtTheRangeRaisesNoFlag() {
        let pickup = Vehicle(name: "Pickup", kind: .gas, combinedMPG: 21, tankGallons: 15.4)
        let montana = MontanaTrip()
        #expect(check(montana, pickup, reserve: 0, fuelAt: [2]) == checked(323, [stretch(montana, 0...2, to: 2, tenths: 3230),
                                                                                 stretch(montana, 3...4, from: 2, tenths: 1782)]))
        // The drive into Libby at 144,358 m is 89.7 mi, one tenth more.
        let longer = MontanaTrip(meters: [2: 144_358])
        let result = check(longer, pickup, reserve: 0, fuelAt: [2])
        #expect(result == checked(323, [stretch(longer, 0...2, to: 2, tenths: 3231, runsOut: (leg: 2, day: 1)),
                                        stretch(longer, 3...4, from: 2, tenths: 1782)]))
        #expect(warnings(result, onDay: 1) == ["323.1 / 323"])
    }

    /// 6.7's illustration, "about 429 mi", with a Fuel stop at Sandpoint and the drive into it 106.0, 106.5 and 106.8 mi long: 429.0 mi to it raise
    /// nothing; 429.5 and 429.8 mi each warn, during that drive, on day 1.
    @Test func sixPointSevensIllustration() {
        let cases: [(meters: Double, tenths: Int, warns: Bool)] = [(170_590, 4290, false), (171_395, 4295, true), (171_878, 4298, true)]
        for (meters, tenths, warns) in cases {
            let trip = MontanaTrip(meters: [3: meters])
            let runsOut: (leg: Int, day: Int)? = warns ? (leg: 3, day: 1) : nil
            #expect(check(trip, camry158, fuelAt: [3]) == checked(429, [stretch(trip, 0...3, to: 3, tenths: tenths, runsOut: runsOut),
                                                                       stretch(trip, 4...4, from: 3, tenths: 729)]), "\(tenths)")
        }
        let half = check(MontanaTrip(meters: [3: 171_395]), camry158, fuelAt: [3])
        #expect(warnings(half, onDay: 1) == ["429.5 / 429"])
    }

    /// A metric region: the range is rounded down once from the exact figure, 429.76 mi × 1.609344 = 691.63 km, "about 691 km"
    /// (not 692, and not 690 from the 429 a metric reader never sees), and a stretch is the sum of the kilometer leaves. With the drive into
    /// Sandpoint at 171,200 m (171.2 km) the 691.0 km to it raise nothing; at 171,300 m, 691.1 km warn. With no Fuel stop the sample's 806.6 km
    /// run out on the drive into Spokane.
    @Test func inAMetricRegionTheRangeIsInKilometersRoundedDownOnce() {
        let at = MontanaTrip(meters: [3: 171_200]), over = MontanaTrip(meters: [3: 171_300])
        #expect(check(at, camry158, fuelAt: [3], unit: .kilometers)
                == checked(691, [stretch(at, 0...3, to: 3, tenths: 6910), stretch(at, 4...4, from: 3, tenths: 1173)], unit: .kilometers))
        let result = check(over, camry158, fuelAt: [3], unit: .kilometers)
        #expect(result == checked(691, [stretch(over, 0...3, to: 3, tenths: 6911, runsOut: (leg: 3, day: 1)),
                                        stretch(over, 4...4, from: 3, tenths: 1173)], unit: .kilometers))
        #expect(warnings(result, onDay: 1) == ["691.1 / 691"])
        let montana = MontanaTrip()
        #expect(check(montana, camry158, unit: .kilometers)
                == checked(691, [stretch(montana, 0...4, tenths: 8066, runsOut: (leg: 4, day: 1))], unit: .kilometers))
    }

    /// The estimated-drive rule (6.7, R15-3). Libby to Sandpoint and Sandpoint to
    /// Spokane have no route: straight lines of 74,758.46 and 94,559.86 m, taken as 74,758 and 94,559 m and scaled to 994/1000,
    /// 74,309 and 93,991 m. The stretch is at least 323.0 mi + 168,300 m = 427.58 mi, "at least 427 mi", within about 429: no
    /// warning, and the day of its first estimate on is not checked (day 2; day 1's measured 233.4 mi cannot run it dry). The estimate itself,
    /// 459.8 mi, is never summed. In kilometers: 519.8 km + 168,300 m = 688.10, "at least 688 km", within about 691.
    @Test func anEstimatedStretchWithinTheRangeByItsLowerBoundIsNotChecked() {
        let montana = MontanaTrip(routed: [0, 1, 2])
        #expect(montana.drives.map(\.isEstimate) == [false, false, false, true, true] as [Bool])
        let inputs = montana.inputs(vehicle: camry158)
        #expect(inputs.straightLines == [nil, nil, nil, 74_309, 93_991] as [Int?])
        #expect(inputs.summary.legs.map(\.tenthsOfMiles) == [1750, 584, 896, 604, 764] as [Int?])
        let result = check(montana, camry158)
        #expect(result == checked(429, [stretch(montana, 0...4, atLeast: 427)], notChecked: [1]))
        #expect(warnings(result, onDay: 0).isEmpty && warnings(result, onDay: 1).isEmpty)
        #expect(!result.isNotChecked(onDay: 0) && result.isNotChecked(onDay: 1))
        #expect(check(montana, camry158, unit: .kilometers) == checked(691, [stretch(montana, 0...4, atLeast: 688)], unit: .kilometers, notChecked: [1]))
    }

    /// At 30% (15.8 × 32 × 0.70 = 353.92, about 353 mi) the measured 323.0 mi do not settle it, but with Libby to Sandpoint's scaled straight
    /// line the bound is 369.17 mi, "at least 369", during that drive: a warning on day 1, printing the whole stretch's bound, 427.
    @Test func anEstimatedStretchWarnsWhenItsLowerBoundAlonePassesTheRange() {
        let montana = MontanaTrip(routed: [0, 1, 2])
        let result = check(montana, camry158, reserve: 30)
        #expect(result == checked(353, [stretch(montana, 0...4, atLeast: 427, runsOut: (leg: 3, day: 1))]))
        #expect(warnings(result, onDay: 1) == ["≥ 427 / 353"])
        #expect(!result.isNotChecked(onDay: 0) && !result.isNotChecked(onDay: 1))
    }

    /// One estimated drive among measured ones: Sandpoint to Spokane alone has no route. Measured 428.3 mi, then its scaled 93,991 m: at least
    /// 486.70, "at least 486", which passes about 429 on that drive. With Libby as a Fuel stop the measured 323.0 mi stretch is checked and
    /// silent, and the one after it, at least 105.3 mi + 93,991 m = 163.70, is not checked: day 1 only.
    @Test func oneEstimatedDriveAmongMeasuredOnes() {
        let montana = MontanaTrip(routed: [0, 1, 2, 3])
        let result = check(montana, camry158)
        #expect(result == checked(429, [stretch(montana, 0...4, atLeast: 486, runsOut: (leg: 4, day: 1))]))
        #expect(warnings(result, onDay: 1) == ["≥ 486 / 429"])
        #expect(check(montana, camry158, fuelAt: [2]) == checked(429, [stretch(montana, 0...2, to: 2, tenths: 3230),
                                                                      stretch(montana, 3...4, from: 2, atLeast: 163)], notChecked: [1]))
    }

    /// The bound is compared as printed, whole against whole, with the same strict "more than": "at least 427 mi" against
    /// "about 427 mi" raises nothing though the bound is 427.58 (the sentence would not read as a warning), and is not checked; against about
    /// 426 it warns. In kilometers, at least 688 (688.10) against about 688 (856 mi at 50%: 428 × 1.609344 = 688.79) raises nothing; against
    /// about 687 (855 mi at 50%: 427.5 × 1.609344 = 687.997) it warns.
    @Test func theBoundsBoundaryInMilesAndKilometers() {
        let montana = MontanaTrip(routed: [0, 1, 2])
        #expect(check(montana, ev(range: 427), reserve: 0) == checked(427, [stretch(montana, 0...4, atLeast: 427)], notChecked: [1]))
        let over = check(montana, ev(range: 426), reserve: 0)
        #expect(over == checked(426, [stretch(montana, 0...4, atLeast: 427, runsOut: (leg: 4, day: 1))]))
        #expect(warnings(over, onDay: 1) == ["≥ 427 / 426"])
        #expect(check(montana, ev(range: 856), reserve: 50, unit: .kilometers)
                == checked(688, [stretch(montana, 0...4, atLeast: 688)], unit: .kilometers, notChecked: [1]))
        let overKm = check(montana, ev(range: 855), reserve: 50, unit: .kilometers)
        #expect(overKm == checked(687, [stretch(montana, 0...4, atLeast: 688, runsOut: (leg: 4, day: 1))], unit: .kilometers))
        #expect(warnings(overKm, onDay: 1) == ["≥ 688 / 687"])
    }

    /// The scaled straight line is never more than the true distance. Against Vincenty on WGS84 (computed outside, pasted
    /// as constants): one degree north at the equator, where a sphere overstates most (111,195.08 m against 110,574.39 m); one degree north at
    /// 26°N in south Texas (against 110,795.72 m); Libby to Sandpoint in Montana (74,976.15 m); one degree east at the equator (111,319.49 m).
    /// The unscaled line passes the reference at the equator and in Texas: without `leastRoadPerMille` the bound could be too long.
    @Test func theScaledStraightLineIsNeverLongerThanTheTrueDistance() {
        let cases: [(from: Coordinate, to: Coordinate, vincenty: Double, scaled: Int)] = [
            (Coordinate(latitude: 0, longitude: 0), Coordinate(latitude: 1, longitude: 0), 110_574.3886, 110_527),
            (Coordinate(latitude: 26, longitude: -98), Coordinate(latitude: 27, longitude: -98), 110_795.7221, 110_527),
            (Coordinate(latitude: 48.38829, longitude: -115.556), Coordinate(latitude: 48.27659, longitude: -116.55325), 74_976.1517, 74_309),
            (Coordinate(latitude: 0, longitude: 0), Coordinate(latitude: 0, longitude: 1), 111_319.4908, 110_527),
        ]
        for (from, to, vincenty, scaled) in cases {
            #expect(TripCostInputs.leastRoadMeters(from: from, to: to) == scaled, "\(from) to \(to)")
            #expect(Double(TripCostInputs.leastRoadMeters(from: from, to: to)) <= vincenty, "\(from) to \(to)")
        }
        #expect(TripCostInputs.leastRoadPerMille == 994)
        #expect(cases[0].from.distance(to: cases[0].to) > cases[0].vincenty && cases[1].from.distance(to: cases[1].to) > cases[1].vincenty)
    }

    /// Each day's flags as its pane would carry them: the warnings' figures, then "not checked" when its Drives estimated note says so.
    func dayFlags(_ check: FuelRangeCheck, days: Int) -> [[String]] {
        (0..<days).map { day in warnings(check, onDay: day) + (check.isNotChecked(onDay: day) ? ["not checked"] : []) }
    }

    /// The Rims trip: North Rim to the South Rim estimated on day 1 (a straight line of 17,786.79 m, scaled to 17,679 m =
    /// 10.99 mi; its road is about 212 mi), 300.0 mi on day 2, 250.0 mi on day 3, no Fuel stop, the Camry's 15.8 gal at 0% (about 505 mi). The
    /// bound is at least 560.98 mi, passing the range only on day 3's drive; he may run dry on day 2. Silence is never allowed on a day the check
    /// could not vouch for: days 1 and 2 are not checked, and day 3 carries the warning.
    @Test func aDayBeforeABoundedWarningIsNeverSilent() {
        let trip = RangeTrip([(36.1979, -112.0526, 0), (36.0544, -112.1401, 0), (35.1983, -111.6513, 1), (35.0844, -106.6504, 2)],
                             routed: [1: 482_803.2, 2: 402_336], dayCount: 3)
        let result = trip.check(camry158)
        #expect(trip.inputs(camry158).straightLines == [17_679, nil, nil] as [Int?])
        #expect(result == .checked(FuelRange(unit: .miles, range: 505, stretches: [trip.stretch(0...2, atLeast: 560, runsOut: (leg: 2, day: 2))],
                                             notCheckedDays: [0, 1])))
        #expect(dayFlags(result, days: 3) == [["not checked"], ["not checked"], ["≥ 560 / 505"]])
    }

    /// An estimate on day 2 and the warning on day 4: 100.0 mi and 50.0 mi measured, the Rims' 17,679 m, then 200.0 mi and 200.0 mi. At least
    /// 560.98 mi passes about 505 only on day 4's drive. Day 1's 100.0 mi cannot run it dry (no note); days 2 and 3 are not checked.
    @Test func anEstimateOnDay2AndTheWarningOnDay4() {
        let trip = RangeTrip([(35.1983, -111.6513, 0), (35.0, -111.0, 0), (36.1979, -112.0526, 1), (36.0544, -112.1401, 1), (35.5, -110.0, 2),
                              (35.0844, -106.6504, 3)], routed: [0: 160_934.4, 1: 80_467.2, 3: 321_868.8, 4: 321_868.8], dayCount: 4)
        let result = trip.check(camry158)
        #expect(result == .checked(FuelRange(unit: .miles, range: 505, stretches: [trip.stretch(0...4, atLeast: 560, runsOut: (leg: 4, day: 3))],
                                             notCheckedDays: [1, 2])))
        #expect(dayFlags(result, days: 4) == [[], ["not checked"], ["not checked"], ["≥ 560 / 505"]])
    }

    /// An estimate in the middle of a measured stretch that it cannot settle: 100.0 mi, 100.0 mi, the Rims' 17,679 m, 100.0 mi, at least 310.99
    /// mi against about 505. Not checked from the estimate's day to the stretch's end; the first day's measured 100.0 mi are vouched for.
    @Test func anEstimateInTheMiddleOfAMeasuredStretch() {
        let trip = RangeTrip([(35.1983, -111.6513, 0), (35.0, -111.0, 0), (36.1979, -112.0526, 1), (36.0544, -112.1401, 1), (35.5, -110.0, 2)],
                             routed: [0: 160_934.4, 1: 160_934.4, 3: 160_934.4], dayCount: 3)
        let result = trip.check(camry158)
        #expect(result == .checked(FuelRange(unit: .miles, range: 505, stretches: [trip.stretch(0...3, atLeast: 310)], notCheckedDays: [1, 2])))
        #expect(dayFlags(result, days: 3) == [[], ["not checked"], ["not checked"]])
    }

    /// Two stretches on one day, one checked and one not: Montana with Libby as a Fuel stop and Sandpoint to Spokane estimated, at 50% (about
    /// 252). The measured 323.0 mi to Libby run out on the drive into it; Libby to Spokane is at least 105.3 mi + 93,991 m = 163.70, "163",
    /// which cannot settle it. Day 2 carries the warning and the note; day 1 nothing.
    @Test func twoStretchesOnOneDayOneCheckedAndOneNot() {
        let montana = MontanaTrip(routed: [0, 1, 2, 3])
        let result = check(montana, camry158, reserve: 50, fuelAt: [2])
        #expect(result == checked(252, [stretch(montana, 0...2, to: 2, tenths: 3230, runsOut: (leg: 2, day: 1)), stretch(montana, 3...4, from: 2, atLeast: 163)],
                                  notChecked: [1]))
        #expect(dayFlags(result, days: 2) == [[], ["323.0 / 252", "not checked"]])
    }

    /// Measured first: a measured part that passes the range before any estimate is certain, and warns where it passes. The pickup's
    /// about 323 mi at 0%; 175.0 + 58.4 + 89.7 mi = 323.1 mi on day 1, the drive into Libby made that evening; then Libby to Sandpoint
    /// estimated (74,309 m) and 72.9 mi. At least 442.17, "442", on day 1, with no note: nothing before it was uncertain.
    @Test func aMeasuredPartPassingBeforeAnEstimateWarnsWhereItPasses() {
        let pickup = Vehicle(name: "Pickup", kind: .gas, combinedMPG: 21, tankGallons: 15.4)
        let montana = MontanaTrip(routed: [0, 1, 2, 4], meters: [2: 144_358], overnight: .waypoint, transfer: .eveningBefore)
        let result = check(montana, pickup, reserve: 0)
        #expect(result == checked(323, [stretch(montana, 0...4, atLeast: 442, runsOut: (leg: 2, day: 0))]))
        #expect(dayFlags(result, days: 2) == [["≥ 442 / 323"], []])
    }

    /// A measured stretch and a bounded one run out on the same day, two lines in trip order: the electric vehicle's 50 mi, Fuel stops at Libby
    /// and Sandpoint, Sandpoint to Spokane estimated. 175.0 mi run out on day 0; on day 1, Libby to Sandpoint's measured 105.3 mi, then
    /// Sandpoint to Spokane's at least 58.40 mi (93,991 m), "at least 58".
    @Test func aMeasuredAndABoundedStretchRunOutOnOneDay() {
        let montana = MontanaTrip(routed: [0, 1, 2, 3])
        let result = check(montana, ev(range: 50), reserve: 0, fuelAt: [2, 3])
        #expect(result == checked(50, [stretch(montana, 0...2, to: 2, tenths: 3230, runsOut: (leg: 0, day: 0)),
                                       stretch(montana, 3...3, from: 2, to: 3, tenths: 1053, runsOut: (leg: 3, day: 1)),
                                       stretch(montana, 4...4, from: 3, atLeast: 58, runsOut: (leg: 4, day: 1))]))
        #expect(warnings(result, onDay: 0) == ["323.0 / 50"])
        #expect(warnings(result, onDay: 1) == ["105.3 / 50", "≥ 58 / 50"])
    }

    /// The check off notes nothing, whatever is estimated. A drive still loading counts exactly as an estimate (R16-2): Libby to
    /// Sandpoint loading in a stretch already estimated changes nothing, at least 427 and not checked on day 2.
    @Test func offNotesNothingAndALoadingDriveCountsAsAnEstimate() {
        let montana = MontanaTrip(routed: [0, 1, 2])
        let off = check(montana, camry158, reserve: nil)
        #expect(off == .off && !off.isNotChecked(onDay: 0) && !off.isNotChecked(onDay: 1))
        let loading = check(montana, camry158, pending: [montana.sandpoint.id])
        #expect(loading == checked(429, [stretch(montana, 0...4, atLeast: 427)], notChecked: [1]))
        #expect(loading == check(montana, camry158))
    }

    /// Gas, diesel, hybrid and plug-in hybrid take the tank × the economy alike: a plug-in hybrid's battery range is not added, since it is costed
    /// on gas alone. An electric vehicle takes its range figure, 300 mi × 0.85 = about 255 mi, never its MPGe (132 × 15.8 × 0.85 would be 1,772)
    /// nor a tank.
    @Test func eachKindOfVehicle() {
        let montana = MontanaTrip()
        let gasLike = [camry158,
                       Vehicle(name: "Diesel", kind: .diesel, fuelGrade: .diesel, combinedMPG: 32, tankGallons: 15.8),
                       Vehicle(name: "Hybrid", kind: .hybrid, combinedMPG: 32, tankGallons: 15.8),
                       Vehicle(name: "Plug-in", kind: .plugInHybrid, combinedMPG: 32, kWhPer100Miles: 30.0, rangeMiles: 42, tankGallons: 15.8)]
        for vehicle in gasLike {
            #expect(check(montana, vehicle) == checked(429, [stretch(montana, 0...4, tenths: 5012, runsOut: (leg: 4, day: 1))]), "\(vehicle.kind)")
        }
        var ev = testEV
        ev.rangeMiles = 300
        ev.tankGallons = 15.8
        let electric = check(montana, ev)
        #expect(electric == checked(255, [stretch(montana, 0...4, tenths: 5012, runsOut: (leg: 2, day: 1))]))
        #expect(warnings(electric, onDay: 1) == ["501.2 / 255"])
    }

    /// 6.7: "A vehicle with no tank size: no check, and the row reads 'Needs the vehicle's tank size'", at any reserve, 0% included, and a plug-in
    /// hybrid's battery range does not stand in for it. An electric vehicle needs its range figure, and a tank does not stand in for that.
    @Test func withNoTankSizeThereIsNoCheck() {
        let montana = MontanaTrip()
        for reserve in [0, 15, 50] {
            #expect(check(montana, camry, reserve: reserve) == .needsTankSize, "\(reserve)%")
        }
        #expect(check(montana, Vehicle(name: "Plug-in", kind: .plugInHybrid, combinedMPG: 40, rangeMiles: 42)) == .needsTankSize)
        #expect(check(montana, camry).warnings(onDay: 1).isEmpty)
        var ev = testEV
        ev.tankGallons = 15.8
        #expect(check(montana, ev) == .needsRange)
    }

    /// The reserve at 0, 15 and 50%: about 505 mi (505.6), 429 (429.76) and 252 (252.8). The sample's 501.2 mi with no Fuel stop fit the first; the
    /// second runs out on the drive into Spokane, the third on the drive into Libby.
    @Test func theReserveAt0And15And50() {
        let montana = MontanaTrip()
        let cases: [(reserve: Int, range: Int, runsOut: (leg: Int, day: Int)?)] = [(0, 505, nil), (15, 429, (leg: 4, day: 1)), (50, 252, (leg: 2, day: 1))]
        for (reserve, range, runsOut) in cases {
            #expect(check(montana, camry158, reserve: reserve) == checked(range, [stretch(montana, 0...4, tenths: 5012, runsOut: runsOut)]), "\(reserve)%")
        }
    }

    /// Any whole percent from 0 to 50 runs, a stored figure off the setting's steps included (R15-3): at 17%, 15.8 × 32 ×
    /// 0.83 = 419.648 mi, about 419 (675.36 km, about 675), and the 501.2 mi run out on the drive into Sandpoint (428.3 > 419). Outside 0 to 50
    /// (an import can bring 51, 60 or −1) is NOT SET: the one parse, `FuelRangeCheck.reserve(stored:)`, reads it as no reserve, so the check is
    /// off, as the row reads (R16-2), before a missing tank. 5% is 480.32 mi, about 480; 45% is 278.08 mi, about 278.
    @Test func anyWholeReserveFrom0To50Runs() {
        let montana = MontanaTrip()
        let seventeen = check(montana, camry158, reserve: 17)
        #expect(seventeen == checked(419, [stretch(montana, 0...4, tenths: 5012, runsOut: (leg: 3, day: 1))]))
        #expect(warnings(seventeen, onDay: 1) == ["501.2 / 419"])
        #expect(shownRange(check(montana, camry158, reserve: 17, unit: .kilometers)) == 675)
        for reserve in [1, 7, 14, 49] { #expect(shownRange(check(montana, camry158, reserve: reserve)) != nil, "\(reserve)") }
        for reserve in [-5, -1, 51, 55, 60, 100, Int.min, Int.max] {
            #expect(FuelRangeCheck.reserve(stored: reserve) == nil && check(montana, camry158, reserve: reserve) == .off, "\(reserve)")
        }
        #expect([0, 17, 50, nil].map { FuelRangeCheck.reserve(stored: $0) } == [0, 17, 50, nil])
        #expect(check(montana, camry, reserve: 51) == .off)
        #expect(check(montana, camry, reserve: 7) == .needsTankSize)
        #expect(shownRange(check(montana, camry158, reserve: 5)) == 480)
        #expect(shownRange(check(montana, camry158, reserve: 45)) == 278)
    }

    /// Off, or no vehicle: nothing is checked and nothing shows. A trip with no drive is checked and has no stretch.
    @Test func offWithNoReserveOrNoVehicle() {
        let montana = MontanaTrip()
        #expect(check(montana, camry158, reserve: nil) == .off)
        #expect(check(montana, nil) == .off)
        #expect(check(montana, nil, reserve: 51) == .off)
        #expect(check(montana, nil).warnings(onDay: 1).isEmpty)
        // A one-stop trip has no second stop to stay at (the fixture's default is stop 1), as `TripCostInputsTests` passes for its lone stop.
        #expect(check(MontanaTrip(stopCount: 1, startPlace: false), camry158, stayAt: 0) == checked(429, []))
    }

    /// Rounded down, never to the nearest: 11.75 gal × 24.68 mpg is 289.99 mi, "about 289". In integers, not floating point: 9.2 gal × 50 mpg ×
    /// 0.85 is exactly 391 mi, which a Double works out as 390.99999999999994 and would show as "about 390".
    @Test func theRangeIsRoundedDownAndExact() {
        let montana = MontanaTrip()
        #expect(shownRange(check(montana, Vehicle(name: "Coupe", kind: .gas, combinedMPG: 24.68, tankGallons: 11.75), reserve: 0)) == 289)
        #expect(shownRange(check(montana, Vehicle(name: "Hybrid", kind: .hybrid, combinedMPG: 50, tankGallons: 9.2))) == 391)
    }

    /// 6.7: a stretch runs "from the start or the last Fuel stop that is not skipped". Libby skipped: the caller leaves it out of `fuelStops`, as it
    /// leaves it out of the stop prices, and the drive that ends there ends nothing; an id no leg arrives at (a stop the plan bridges, or one gone
    /// from the trip) ends nothing either. Libby kept: two stretches, neither too long.
    @Test func aSkippedFuelStopEndsNoStretch() {
        let montana = MontanaTrip()
        let whole = checked(429, [stretch(montana, 0...4, tenths: 5012, runsOut: (leg: 4, day: 1))])
        #expect(check(montana, camry158) == whole)
        #expect(montana.inputs(vehicle: camry158).fuelRange(reservePercent: 15, fuelStops: [UUID()], unit: .miles) == whole)
        #expect(check(montana, camry158, fuelAt: [2]) == checked(429, [stretch(montana, 0...2, to: 2, tenths: 3230),
                                                                      stretch(montana, 3...4, from: 2, tenths: 1782)]))
    }

    /// Two stretches and one too long: at a 50% reserve (about 252 mi) with a Fuel stop at Libby, the 323.0 mi to Libby run out on the drive into it;
    /// the 178.2 mi after it do not.
    @Test func twoStretchesAndOnlyOneIsTooLong() {
        let montana = MontanaTrip()
        let result = check(montana, camry158, reserve: 50, fuelAt: [2])
        let first = stretch(montana, 0...2, to: 2, tenths: 3230, runsOut: (leg: 2, day: 1))
        #expect(result == checked(252, [first, stretch(montana, 3...4, from: 2, tenths: 1782)]))
        #expect(result.warnings(onDay: 1) == [first])
        #expect(result.warnings(onDay: 0).isEmpty)
        #expect(warnings(result, onDay: 1) == ["323.0 / 252"])
    }

    /// The stretch from the last Fuel stop to the trip's end counts: with a Fuel stop at Logan Pass and a 50% reserve, the 326.2 mi on to Spokane
    /// pass about 252 mi on the drive into Sandpoint (58.4 + 89.6 + 105.3 = 253.3). A Fuel stop at the trip's last stop ends the last stretch there
    /// and opens none.
    @Test func theStretchToTheTripsEndCounts() {
        let montana = MontanaTrip()
        let result = check(montana, camry158, reserve: 50, fuelAt: [0])
        #expect(result == checked(252, [stretch(montana, 0...0, to: 0, tenths: 1750),
                                        stretch(montana, 1...4, from: 0, tenths: 3262, runsOut: (leg: 3, day: 1))]))
        #expect(warnings(result, onDay: 1) == ["326.2 / 252"])
        #expect(check(montana, camry158, reserve: 50, fuelAt: [0, 4]) == checked(252, [stretch(montana, 0...0, to: 0, tenths: 1750),
                                                                                    stretch(montana, 1...4, from: 0, to: 4, tenths: 3262, runsOut: (leg: 3, day: 1))]))
    }

    /// Three boundaries of the stretch loop. (a) Fuel stops at Libby and Sandpoint, one after the other, at 50% (about 252
    /// mi): 323.0 mi to Libby run out on the drive into it; 105.3 mi from Libby to Sandpoint and 72.9 mi on are stretches of one leg each. (b) No
    /// start place and a Fuel stop at Logan Pass, the first stop: no leg arrives there, so it ends nothing (the tank is full at the start
    /// anyway), and the trip is one stretch of 58.4 + 89.6 + 105.3 + 72.9 = 326.2 mi, passing 252 on the drive into Sandpoint. (c) Two
    /// stretches running out on one day: with 600,000 m (372.8 mi) into Sandpoint and on to Spokane and a Fuel stop at Sandpoint, the pickup's
    /// about 323 mi runs out on both, and day 1 carries two warnings, in trip order.
    @Test func fuelStopsInARowAFirstStopWithNoDriveInAndTwoWarningsOnOneDay() {
        let montana = MontanaTrip()
        #expect(check(montana, camry158, reserve: 50, fuelAt: [2, 3])
                == checked(252, [stretch(montana, 0...2, to: 2, tenths: 3230, runsOut: (leg: 2, day: 1)), stretch(montana, 3...3, from: 2, to: 3, tenths: 1053),
                                 stretch(montana, 4...4, from: 3, tenths: 729)]))
        let noStart = MontanaTrip(startPlace: false)
        #expect(noStart.inputs(vehicle: camry158).summary.legs.map(\.tenthsOfMiles) == [584, 896, 1053, 729] as [Int?])
        #expect(check(noStart, camry158, reserve: 50, fuelAt: [0]) == checked(252, [stretch(noStart, 0...3, tenths: 3262, runsOut: (leg: 2, day: 1))]))
        let pickup = Vehicle(name: "Pickup", kind: .gas, combinedMPG: 21, tankGallons: 15.4)
        let long = MontanaTrip(meters: [3: 600_000, 4: 600_000])
        let result = check(long, pickup, reserve: 0, fuelAt: [3])
        #expect(result == checked(323, [stretch(long, 0...3, to: 3, tenths: 6958, runsOut: (leg: 3, day: 1)),
                                        stretch(long, 4...4, from: 3, tenths: 3728, runsOut: (leg: 4, day: 1))]))
        #expect(warnings(result, onDay: 1) == ["695.8 / 323", "372.8 / 323"])
    }

    /// The arithmetic's ceilings (a tank and an economy of 10,000, a range of 10,000 mi, no reserve) stay inside `Int`: 10^14 millionths of a
    /// mile, 100,000,000 mi, and in kilometers 10^14 × 25,146 / 15,625,000,000 = 160,934,400 km; the electric one 10,000 mi, 16,093.44 km, 16,093.
    @Test func theCeilingsStayInsideInt() {
        let montana = MontanaTrip()
        let widest = Vehicle(name: "Ceiling", kind: .gas, combinedMPG: 10_000, tankGallons: 10_000)
        #expect(shownRange(check(montana, widest, reserve: 0)) == 100_000_000)
        #expect(shownRange(check(montana, widest, reserve: 0, unit: .kilometers)) == 160_934_400)
        var ev = testEV
        ev.rangeMiles = 10_000
        #expect(shownRange(check(montana, ev, reserve: 0)) == 10_000)
        #expect(shownRange(check(montana, ev, reserve: 0, unit: .kilometers)) == 16_093)
    }

    /// What a vehicle lacks is one rule, the check's and Trip Settings' row's: the tank for gas, diesel, hybrid and plug-in hybrid, the range for
    /// an electric vehicle; nothing once it has the figure.
    @Test func whatAVehicleLacks() {
        var ev = testEV
        ev.rangeMiles = nil
        #expect(camry.fuelRangeNeed == .needsTankSize && camry158.fuelRangeNeed == nil)
        #expect(Vehicle(name: "Plug-in", kind: .plugInHybrid, combinedMPG: 40, rangeMiles: 42).fuelRangeNeed == .needsTankSize)
        #expect(ev.fuelRangeNeed == .needsRange)
        ev.rangeMiles = 300
        #expect(ev.fuelRangeNeed == nil)
        ev.rangeMiles = 0
        #expect(ev.fuelRangeNeed == .needsRange, "a range the arithmetic cannot take needs one")
        #expect(Vehicle(name: "Odd", kind: .gas, combinedMPG: 32, tankGallons: 0).fuelRangeNeed == .needsTankSize)
    }

    /// A drive still loading has no shown distance and counts by its scaled straight line, as an estimate does (R16-2); when its
    /// route lands it is measured, and nothing is remembered. Sandpoint loading, its routed leg (169.5 mi) not yet counted, 74,309 m instead:
    /// at 50% (about 252) the measured 323.0 mi to Libby already pass the range before the loading drive, which is certain, so the warning
    /// stays on the drive into Libby, at least 442 (442.07), no note. With Libby a Fuel stop: 323.0 mi warn there; Libby to Spokane is at
    /// least 119 (119.07), not checked on day 2. Landed: the measured figures, 501.2 and 178.2 mi.
    @Test func aLoadingDriveCountsByItsBoundUntilItLands() {
        let montana = MontanaTrip()
        let pending: Set<UUID> = [montana.sandpoint.id]
        #expect(montana.inputs(vehicle: camry158, pending: pending).straightLines == [nil, nil, nil, 74_309, nil] as [Int?])
        #expect(check(montana, camry158, reserve: 50, pending: pending) == checked(252, [stretch(montana, 0...4, atLeast: 442, runsOut: (leg: 2, day: 1))]))
        let split = check(montana, camry158, reserve: 50, fuelAt: [2], pending: pending)
        #expect(split == checked(252, [stretch(montana, 0...2, to: 2, tenths: 3230, runsOut: (leg: 2, day: 1)), stretch(montana, 3...4, from: 2, atLeast: 119)],
                                 notChecked: [1]))
        #expect(check(montana, camry158, reserve: 50, fuelAt: [2])
                == checked(252, [stretch(montana, 0...2, to: 2, tenths: 3230, runsOut: (leg: 2, day: 1)), stretch(montana, 3...4, from: 2, tenths: 1782)]))
    }

    /// Measured first (R16-2): 600.0 mi measured on day 1 against about 505, then day 2's drive loading. A fact already
    /// established is never withdrawn by a later unknown: day 1 warns, at least 600.0 mi + the loading drive's 104,315 m = 664.82, "664"; day 2
    /// cannot run dry again and reads nothing of the check.
    @Test func aMeasuredOverrunIsNeverWithdrawnByALaterLoadingDrive() {
        let trip = RangeTrip([(36.1979, -112.0526, 0), (36.0544, -112.1401, 0), (35.1983, -111.6513, 1)], routed: [0: 965_606.4, 1: 160_934.4], dayCount: 2)
        let result = trip.check(camry158, pending: [2])
        #expect(trip.inputs(camry158, pending: [2]).straightLines == [nil, 104_315] as [Int?])
        #expect(result == .checked(FuelRange(unit: .miles, range: 505, stretches: [trip.stretch(0...1, atLeast: 664, runsOut: (leg: 0, day: 0))])))
        #expect(dayFlags(result, days: 2) == [["≥ 664 / 505"], []])
    }

    /// Every drive loading (the Rims trip, all three drives pending): at least 17,679 + 104,315 + 452,120 m = 356.74 mi. Against about
    /// 505 every driving day is not checked and nothing warns; against an electric car's 50 mi the bound passes on day 2's drive (75.8), which
    /// warns, and day 1 before it is not checked.
    @Test func everyDriveLoading() {
        let trip = RangeTrip([(36.1979, -112.0526, 0), (36.0544, -112.1401, 0), (35.1983, -111.6513, 1), (35.0844, -106.6504, 2)],
                             routed: [1: 482_803.2, 2: 402_336], dayCount: 3)
        let all: Set<Int> = [1, 2, 3]
        #expect(trip.inputs(camry158, pending: all).straightLines == [17_679, 104_315, 452_120] as [Int?])
        let slow = trip.check(camry158, pending: all)
        #expect(slow == .checked(FuelRange(unit: .miles, range: 505, stretches: [trip.stretch(0...2, atLeast: 356)], notCheckedDays: [0, 1, 2])))
        #expect(dayFlags(slow, days: 3) == [["not checked"], ["not checked"], ["not checked"]])
        let short = trip.check(ev(range: 50), pending: all)
        #expect(short == .checked(FuelRange(unit: .miles, range: 50, stretches: [trip.stretch(0...2, atLeast: 356, runsOut: (leg: 1, day: 1))],
                                            notCheckedDays: [0])))
        #expect(dayFlags(short, days: 3) == [["not checked"], ["≥ 356 / 50"], []])
    }

    /// The bound is worked from a drive's two coordinates, never its `meters` (R16-2): an estimated leg carrying forecast metres
    /// far beyond its straight line, as a split drive's half will (the routed drive plus a detour), gives exactly the bound of a plain estimate
    /// between the same two places.
    @Test func theBoundComesFromTheCoordinatesNeverTheMetres() {
        let points: [(latitude: Double, longitude: Double, day: Int)] = [(36.1979, -112.0526, 0), (36.0544, -112.1401, 0), (35.1983, -111.6513, 1)]
        let plain = RangeTrip(points, routed: [1: 482_803.2], dayCount: 2)
        let half = RangeTrip(points, routed: [1: 482_803.2], estimated: [0: 350_000], dayCount: 2)
        #expect(plain.inputs(camry158).straightLines == [17_679, nil] as [Int?] && half.inputs(camry158).straightLines == [17_679, nil] as [Int?])
        #expect(half.check(ev(range: 300)) == plain.check(ev(range: 300)))
    }

    /// The economy is the trip's basis, as fuel is costed: highway, 15.8 × 39 × 0.85 = 523.77, about 523; custom 27.5, 369.325, about 369. A
    /// basis the vehicle has no figure for (Highway on a car saved with no highway figure) needs the vehicle's economy; the tank comes first.
    /// Custom with no figure, which no writer stores, is unknown. A tank or a range the arithmetic cannot take says what it needs, as a
    /// missing one does, so the row never reads on over a silent check.
    @Test func theTripsEconomy() {
        let montana = MontanaTrip()
        #expect(shownRange(check(montana, camry158, mpgBasis: .highway)) == 523)
        #expect(shownRange(check(montana, camry158, mpgBasis: .custom(27.5))) == 369)
        #expect(check(montana, camry158, mpgBasis: .custom(nil)) == .unknown)
        #expect(check(montana, Vehicle(name: "No rating", kind: .gas, highwayMPG: 39, tankGallons: 15.8)) == .needsEconomy)
        var noHighway = camry158
        noHighway.highwayMPG = nil
        #expect(check(montana, noHighway, mpgBasis: .highway) == .needsEconomy)
        #expect(check(montana, noHighway) == checked(429, [stretch(montana, 0...4, tenths: 5012, runsOut: (leg: 4, day: 1))]), "Combined still runs")
        #expect(FuelRangeCheck.need(vehicle: noHighway, mpgBasis: .highway) == .needsEconomy)
        #expect(FuelRangeCheck.need(vehicle: noHighway, mpgBasis: .combined) == nil)
        #expect(FuelRangeCheck.need(vehicle: camry, mpgBasis: .custom(nil)) == .needsTankSize, "the tank first")
        #expect(check(montana, noHighway, mpgBasis: .highway).warnings(onDay: 1).isEmpty, "no day speaks while the check cannot run")
        for tank in [0, -1, 10_000.01, Double.nan, Double.infinity] {
            #expect(check(montana, Vehicle(name: "Odd", kind: .gas, combinedMPG: 32, tankGallons: tank)) == .needsTankSize, "\(tank)")
        }
        var ev = testEV
        for miles in [0, -300, 10_001] {
            ev.rangeMiles = miles
            #expect(check(montana, ev) == .needsRange, "\(miles)")
        }
    }

    /// The sample with the real car: EPA's 2023 Toyota Camry LE/SE (id 45724; 28, 39, 32 mpg). EPA's data has no tank size, so the check needs his
    /// until he types one. With Toyota's 15.8 gal at 15%, the 501.2 mi with no Fuel stop pass about 429 mi on the last drive; a Fuel stop at Libby
    /// splits them into 323.0 and 178.2 mi and nothing is flagged.
    @Test func montanaWithTheRealCamry() async throws {
        let entry = try await EPACatalog().entry(year: 2023, make: "Toyota", model: "Camry LE/SE", id: 45724)
        #expect(mpgFigures(entry) == [28, 39, 32])
        var car = entry.vehicle()
        #expect(car.name == "2023 Toyota Camry LE/SE")
        #expect(car.tankGallons == nil)
        let montana = MontanaTrip()
        #expect(check(montana, car) == .needsTankSize)
        car.tankGallons = 15.8
        #expect(warnings(check(montana, car), onDay: 1) == ["501.2 / 429"])
        let libby = check(montana, car, fuelAt: [2])
        #expect(shownRange(libby) == 429 && libby.warnings(onDay: 0).isEmpty && libby.warnings(onDay: 1).isEmpty)
    }
}

/// A trip of stops given as (latitude, longitude, day), with no start place, laid out by IterPlan's own `Scheduler` and `TripDayLayout` as
/// `MontanaTrip` is. `routed[i]` is the metres of drive i (into stop i + 1); a drive not routed is the scheduler's straight-line estimate.
struct RangeTrip {
    let trip: Trip
    let layout: TripDayLayout

    /// - `estimated`: drives given as an estimate with these metres (a forecast, as a split drive's half carries), not the scheduler's own.
    init(_ points: [(latitude: Double, longitude: Double, day: Int)], routed: [Int: Double], estimated: [Int: Double] = [:], dayCount: Int) {
        let places = points.indices.map { index in
            Place(name: "Stop \(index)", coordinate: Coordinate(latitude: points[index].latitude, longitude: points[index].longitude),
                  timeZoneIdentifier: "America/Phoenix", category: .landscape, origin: .user)
        }
        let stops = points.indices.map { Stop(place: places[$0], dayIndex: points[$0].day, session: .goldenMorning, kind: .waypoint) }
        let trip = Trip(name: "Range", startDay: LocalDay(year: 2027, month: 6, day: 12), dayCount: dayCount, stops: stops, startPlaceID: nil)
        var legs: [LegKey: Leg] = [:]
        for (index, meters) in routed {
            legs[LegKey(stops[index].id, stops[index + 1].id)] = Leg(from: places[index].coordinate, to: places[index + 1].coordinate,
                                                                     seconds: meters / 25, meters: meters, isEstimate: false)
        }
        for (index, meters) in estimated {
            legs[LegKey(stops[index].id, stops[index + 1].id)] = Leg(from: places[index].coordinate, to: places[index + 1].coordinate,
                                                                     seconds: meters / 25, meters: meters, isEstimate: true)
        }
        self.trip = trip
        self.layout = TripDayLayout.make(trip: trip, start: nil, schedule: Scheduler().schedule(trip: trip, start: nil, windows: [:], legs: legs),
                                         lights: [:], suggestions: [])
    }

    /// - `pending`: stops (by index) whose drive in is still loading.
    func inputs(_ vehicle: Vehicle, pending: Set<Int> = []) -> TripCostInputs {
        TripCostInputs(layout: layout, trip: trip, vehicle: vehicle, legStates: Array(repeating: nil, count: TripCostInputs.drives(layout).count),
                       now: MontanaTrip.now, pending: Set(pending.map { trip.stops[$0].id }))
    }

    func check(_ vehicle: Vehicle, reserve: Int = 0, pending: Set<Int> = []) -> FuelRangeCheck {
        inputs(vehicle, pending: pending).fuelRange(reservePercent: reserve, fuelStops: [], unit: .miles)
    }

    func stretch(_ legs: ClosedRange<Int>, atLeast: Int, runsOut: (leg: Int, day: Int)? = nil) -> FuelRange.Stretch {
        FuelRange.Stretch(legs: legs, from: nil, to: nil, length: .atLeast(whole: atLeast), runsOutOnLeg: runsOut?.leg, runsOutOnDay: runsOut?.day)
    }
}
