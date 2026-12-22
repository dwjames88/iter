import Foundation
import IterCosts
import IterFeatures
import IterModel
import IterPlan
import IterSources

/// The cost views' states, for previews and the Mac references. Each is made by the app's own trip-cost model (`TripCostsModel`
/// over an `InMemoryCostsStore`) from the foundation's samples (`CostsPreviewData`), so every figure on show is one the arithmetic gave;
/// only the input a state needs is set here (a vehicle taken away, a price typed, a leg's start unknown). The schedule's facts (Leave,
/// Arrive, Stops, the flags) are the foundation's fixtures until the scheduler supplies them. Montana (SAMPLE-DATA 6) and
/// Canyon Country (the app's sample), each at its own clock, en_US, the device on Mountain time. The flags' gallery
/// (`everyFlag()`) is the one exception: a made-up trip of its own, with its one day's facts and flags written by hand. Nothing reads the
/// clock or the network, and no model is opened.
@MainActor
enum CostsPreviewValues {
    static let locale = Locale(identifier: "en_US")
    static let deviceZone = TimeZone(identifier: "America/Denver")!

    /// One trip's costs as its screens show them.
    struct Sample {
        let bar: CostsBarValues?
        let days: [DayCostValues]
        /// The schedule's facts the sample has: both Montana days; Canyon Country's Thursday only; the gallery's one made-up day.
        let schedule: [DayScheduleFacts]
        let driveFuel: [DriveFuelValue]
        /// Summary (2.12); nil only before the model has a trip.
        let summary: SummaryCostValues?
        let today: LocalDay

        /// Day `index` as the trip shows it, or (`onSelectDay`) as Summary does.
        @MainActor func pane(_ index: Int, onSelectDay: (() -> Void)? = nil) -> DayPane {
            guard let facts = schedule.first(where: { $0.dayIndex == index }), days.indices.contains(index) else {
                preconditionFailure("The sample has no day \(index)")
            }
            return DayPane(facts, days[index], deviceZone: CostsPreviewValues.deviceZone, today: today, onSelectDay: onSelectDay)
        }

        /// The Costs bar, its actions doing nothing but answering as the model does; `refused`: Your price as it is after "21" was
        /// refused; `drawsPriceFocused`: Your price as it is while it has focus.
        @MainActor func costsBar(refused: Bool = false, drawsPriceFocused: Bool = false) -> CostsBar {
            guard let bar else { preconditionFailure("A trip with no stops has no Costs bar") }
            let refusal = refused ? bar.yourPrice.flatMap { FieldRefusal(.invalid(CostsPreviewValues.priceRefusal), for: $0) } : nil
            return CostsBar(bar, onOpenSummary: {}, onChooseVehicle: {}, onCommitPrice: { _ in .saved }, onUseAverages: {},
                            onUseLastPrice: { .saved }, refusal: refusal, drawsPriceFocused: drawsPriceFocused)
        }
    }

    /// The model's sentence for a gas price out of range (`CostsText.priceRangeMessage`), as a refused entry shows it.
    static let priceRefusal = CostsText.priceRangeMessage(.gallons, locale: locale)

    // MARK: Montana (SAMPLE-DATA 6)

    /// Case A: the Camry, the seeded EIA week, no typed price (frames 15 to 19).
    static let montana = montanaSample()

    /// Frame 20: Libby's own price, $3.199 for Regular, entered Jun 11, prices legs 4 and 5: two sources.
    static let mixed = montanaSample { base, seed in
        seed.stops[base.stopIDs[2]]?.fuelPrice = TypedPrice(milli: 3_199, setAt: base.typedAt, grade: .regular)
    }

    /// No vehicle saved: Fuel "–" with Choose Vehicle, Total = Lodging, no price line.
    static let noVehicle = montanaSample { _, seed in seed.vehicles = [] }

    /// The last drive leaves from a place with no state (outside the US), so no average prices it: "15.7 gal · 4 of 5 legs priced", and
    /// Add Price on that drive's row.
    static let partlyPriced = montanaSample(basis: { $0.legStarts[4] = nil })

    /// Day 2's second drive (Libby to Sandpoint) still being routed (2.5 States): its day's Driving, Distance, Fuel and total "–".
    static let drivesLoading = montanaSample(basis: { basis in
        basis.pending = [montanaBase.stopIDs[3]]
        basis.driving = DrivingMinutes(perLeg: [225, 89, 97, nil, 85], perDay: [314, nil], trip: nil)
    })

    /// The week's regional price not yet answered: "Finding the regional price…".
    static let finding = montanaSample(regional: .live(UnaskedFuelPrices()))

    /// Before the regional source is enabled: no average prices a leg, and, with a price used on another trip, "Use $3.098 (last used)".
    static let regionalOff = montanaSample(seed: { _, seed in seed.lastPrices = LastPrices(gasMilli: 3_098) }, regional: .off)

    /// His own price for the trip, $3.199, typed in the Costs bar: Use Averages beside it.
    static let typed = montanaSample { base, seed in
        seed.trips[base.trip.id] = TripCostFields(gasPrice: TypedPrice(milli: 3_199, setAt: base.typedAt, grade: .regular))
    }

    /// An electric vehicle, 25.0 kWh/100 mi, at his $0.160 per kWh: Your price per kWh, and no gas line (2.5).
    static let electric = montanaSample { base, seed in
        let car = Vehicle(name: "Test EV", kind: .electric, fuelGrade: .electricity, kWhPer100Miles: 25)
        seed.vehicles = [GarageVehicle(vehicle: car, isDefault: true, createdAt: base.typedAt, updatedAt: base.typedAt)]
        seed.trips[base.trip.id] = TripCostFields(electricityPriceMilli: 160)
    }

    /// The Montana trip with its stops taken away: no Costs bar (2.5 States), and Summary with Vehicle and Price only (2.12).
    static let emptyTrip: Sample = {
        let base = montanaBase
        let trip = Trip(name: base.trip.name, startDay: base.trip.startDay, dayCount: base.trip.dayCount)
        let basis = TripCostBasis(trip: trip, layout: TripDayLayout(groups: []), legStarts: [], pending: [],
                                  driving: DrivingMinutes(perLeg: [], perDay: [0, 0], trip: 0), stopNames: [:], startName: nil)
        return sample(model(tripID: trip.id, seed: base.seed, regional: .seeded([base.seededAverage]), now: base.now, basis: basis),
                      schedule: [], now: base.now)
    }()

    // MARK: Canyon Country (the app's sample, SAMPLE-DATA 4)

    /// No vehicle, no price, two unpriced 1-night stays, every drive a straight-line estimate (frames 06, 10, 11).
    static let sample = canyonSample()

    // MARK: The flags' gallery (a made-up day: neither sample)

    /// Every flag a Day pane shows today, at once, for the flags' look (`day-pane-flags`): day 2, Tue, Apr 11, 2028, of a made-up trip
    /// ("Example Lodge → Example Springs"). The day's facts and its five schedule flags are written here by hand: the scheduler was never
    /// asked for this day, and no sample day has this combination. They are given out of order, so the pane's order is
    /// `DayPaneFlag.forDay`'s. The costs are the model's on the made-up trip and give the other two. Nothing is read from Montana or
    /// Canyon Country, so a change to either cannot move this image. Each flag is true of what the pane draws:
    /// - Leave 6:40 AM, before the 8:00 AM day start, from a flexible opener (Example Pass) timed back from Example Overlook's fixed
    ///   11:50 AM: Leaves before 8:00 AM.
    /// - The lodge reached at 7:10 AM, after that 6:40 AM leave-by: No rest, in its leave-by form; and a stop that does not fit.
    /// - Driving 9 h 5 min, over the 8 h limit; Arrive about 10:25 PM, after the 10:00 PM latest.
    /// - No stay for the night after it, which is not the trip's last (Lodging "–"); Example Pass to Example Overlook is a straight-line
    ///   estimate.
    /// One pair cannot both be true of a day: No rest's day-start form ("Arrives 9:00 AM, after the 8:00 AM day start") and Leaves before.
    /// The scheduler gives the first only to an opening run that leaves forward, when freed, after the start, and the second only to one
    /// timed back before it (`Scheduler`'s `timeOpeningRun`). Both kinds are kept, No rest in the form that can stand beside Leaves before;
    /// a view test pins the day-start form on its own. The range warning is not here in either form, "No fuel stop" or "No charging
    /// stop" (`noFuelStop(…, refill:)`): the pane passes `fuelRange: []` until the fuel range check gives it its warnings, and that
    /// check's own references draw both.
    static func everyFlag() -> Sample {
        let zone = deviceZone
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        func at(_ day: LocalDay, _ hour: Int, _ minute: Int) -> Date {
            calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: hour, minute: minute))!
        }
        func place(_ name: String, _ latitude: Double, _ longitude: Double) -> Place {
            Place(name: name, coordinate: Coordinate(latitude: latitude, longitude: longitude), timeZoneIdentifier: zone.identifier,
                  category: .landscape, origin: .user)
        }
        let start = place("Example Junction", 39.74, -104.99)
        let stops = [
            Stop(place: place("Example Lodge", 39.64, -106.37), dayIndex: 0, session: .goldenMorning, kind: .lodging),
            Stop(place: place("Example Pass", 39.43, -106.10), dayIndex: 1, session: .goldenMorning, dwellMinutes: 30, kind: .waypoint),
            Stop(place: place("Example Overlook", 38.57, -107.73), dayIndex: 1, session: .goldenMorning, dwellMinutes: 335,
                 fixedArrival: LocalTime(hour: 11, minute: 50), kind: .waypoint),
            Stop(place: place("Example Springs", 37.27, -107.88), dayIndex: 1, session: .goldenMorning, kind: .waypoint),
            Stop(place: place("Example Lake", 37.94, -107.81), dayIndex: 2, session: .goldenMorning, kind: .waypoint),
        ]
        let trip = Trip(name: "Every Flag", startDay: LocalDay(year: 2028, month: 4, day: 10), dayCount: 3, stops: stops,
                        startPlaceID: start.id)
        // Each drive's metres and minutes; Tuesday's three come to 515.3 mi and 9 h 5 min, the second of them an estimate.
        let places = [start] + stops.map(\.place), ids = [start.id] + stops.map(\.id)
        let meters: [Double] = [160_000, 136_800, 225_300, 467_200, 80_000], minutes = [120, 95, 150, 300, 60]
        var legs: [LegKey: Leg] = [:]
        for index in stops.indices {
            legs[LegKey(ids[index], ids[index + 1])] = Leg(from: places[index].coordinate, to: places[index + 1].coordinate,
                                                           seconds: Double(minutes[index] * 60), meters: meters[index],
                                                           isEstimate: index == 2)
        }
        let schedule = Scheduler().schedule(trip: trip, start: start, windows: [:], legs: legs)
        let layout = TripDayLayout.make(trip: trip, start: start, schedule: schedule, lights: [:], suggestions: [])
        let basis = TripCostBasis(trip: trip, layout: layout, legStarts: places.dropLast().map { $0.coordinate }, pending: [],
                                  driving: DrivingMinutes(perLeg: minutes, perDay: [120, 545, 60], trip: 725),
                                  stopNames: Dictionary(uniqueKeysWithValues: stops.map { ($0.id, $0.place.name) }), startName: start.name)
        // His own price for the trip and a 30 mpg car, so Fuel and Day total have figures: 17.2 gal, $56.75.
        let now = at(LocalDay(year: 2028, month: 4, day: 9), 18, 0)
        let car = Vehicle(name: "Test Car", kind: .gas, fuelGrade: .regular, combinedMPG: 30)
        let seed = CostsSeed(trips: [trip.id: TripCostFields(gasPrice: TypedPrice(milli: 3_299, setAt: now, grade: .regular))],
                             vehicles: [GarageVehicle(vehicle: car, isDefault: true, createdAt: now, updatedAt: now)])
        let tuesday = trip.day(1)
        let rest = DayPaneFlag.NoRest(freedAt: at(tuesday, 7, 10), freed: .arrival, against: .leaveBy, againstAt: at(tuesday, 6, 40),
                                      zone: zone)
        let facts = DayScheduleFacts(dayIndex: 1, date: tuesday, routeFrom: stops[0].place.name, routeTo: stops[3].place.name,
                                     leave: at(tuesday, 6, 40), leaveZone: zone, arrive: at(tuesday, 22, 25), arriveZone: zone,
                                     arriveIsAbout: true, stops: 3, skipped: 0,
                                     flags: [.arrivesAfterLatest(LocalTime(hour: 22, minute: 0)), .overDrivingLimit(minutes: 480),
                                             .leavesBeforeDayStart(LocalTime(hour: 8, minute: 0)), .noRest(rest), .doesNotFit])
        return sample(model(tripID: trip.id, seed: seed, regional: .off, now: now, basis: basis), schedule: [facts], now: now)
    }

    // MARK: Making them

    private static let montanaBase = CostsPreviewData.montana()

    /// Montana with one input changed: the trip's views' states, and Summary's (`CostsPreviewValues+Summary.swift`).
    static func montanaSample(seed edit: (MontanaCosts, inout CostsSeed) -> Void = { _, _ in }, regional: RegionalPrices? = nil,
                              basis change: (inout TripCostBasis) -> Void = { _ in }) -> Sample {
        let base = montanaBase
        var seed = base.seed
        edit(base, &seed)
        var basis = base.basis
        change(&basis)
        let costs = model(tripID: base.trip.id, seed: seed, regional: regional ?? .seeded([base.seededAverage]), now: base.now, basis: basis)
        return sample(costs, schedule: base.schedule, now: base.now)
    }

    /// Canyon Country as the foundation gives it: Thursday's facts as the scheduler gives them under the trip's own settings (no flag).
    private static func canyonSample() -> Sample {
        let canyon = CostsPreviewData.canyonCountryCosts()
        let costs = model(tripID: canyon.basis.trip.id, seed: .empty, regional: .seeded([montanaBase.seededAverage]), now: canyon.now,
                          basis: canyon.basis)
        return sample(costs, schedule: [canyon.thursday], now: canyon.now)
    }

    private static func model(tripID: UUID, seed: CostsSeed, regional: RegionalPrices, now: Date, basis: TripCostBasis) -> TripCostsModel {
        let model = TripCostsModel(tripID: tripID, store: InMemoryCostsStore(now: { now }, seed: seed), regional: regional, now: { now },
                                   timeZone: deviceZone, locale: locale, unit: .miles)
        model.update(basis)
        return model
    }

    private static func sample(_ model: TripCostsModel, schedule: [DayScheduleFacts], now: Date) -> Sample {
        Sample(bar: model.bar, days: model.days, schedule: schedule, driveFuel: model.driveFuel, summary: model.summary,
               today: LocalDay(now, in: deviceZone))
    }
}

/// A regional source nobody asks: a preview's model is never opened, so its legs wait for the week's figure ("Finding the regional
/// price…"), as a trip's do between opening and the answer.
private struct UnaskedFuelPrices: FuelPriceProviding {
    var descriptor: SourceDescriptor { SourceCatalogue.eiaRetailFuel }
    func prices(for grade: FuelPriceGrade) async -> [FuelPrice] { [] }
}
