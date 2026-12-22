# IterCosts

Pure trip-cost logic ported from the web road-trip planner (`Roadtrip-Planner`): vehicles, EPA fuel economy, fuel and lodging cost, and
per-leg, per-day and trip figures. One target, `IterCosts` (this folder), with `Garage/` (vehicles, the EPA
lookup), `Regions/` (which US state a coordinate is in) and `Costs/` (the arithmetic); tests in `Tests/IterCostsTests`. No library product: other targets depend on it by name. Foundation, Compression (the bundled EPA files; the bundled state outlines are plain words), IterModel and IterPlan (for the adapter), no UI, MapKit, network or
storage. Fuel is in US units; a distance is tenths of a mile, and of a kilometer for a metric region (RP21, DESIGN 6.1).

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
cd Packages/Iter && swift test -j 2 --filter IterCostsTests
# the bundled dataset first: the packed files decode, then a walk of all 50,639 entries:
swift test -j 2 --filter EPABundleTests
```

## API

```swift
// Garage/
struct Vehicle: Hashable, Sendable, Identifiable      // Kind {gas, diesel, hybrid, plugInHybrid, electric}, FuelGrade: String raw values
enum RefillKind: String { fuel, charge }             // static func of(_ kind: Vehicle.Kind?) -> RefillKind: electric charges, every other kind and no vehicle take fuel
  // id, name, year, make, model, trim, kind, fuelGrade, cityMPG, highwayMPG, combinedMPG (never MPGe),
  // kWhPer100Miles, rangeMiles, tankGallons, epaID (nil = manual vehicle)
struct EPAEntry: Hashable, Sendable, Identifiable     // one dataset row + year/make/model; func vehicle(id:) -> Vehicle
actor EPACatalog { init(directory: URL); init()       // years.json + {year}.json.lzfse (Tools/epa); init() is the bundled Resources/EPA; a year is decompressed lazily and kept
  func years() throws -> [Int]; func makes(year:) throws -> [String]
  func models(year:make:) throws -> [String]; func trims(year:make:model:) throws -> [EPAEntry] }
enum EPACatalogError: Error, Equatable { case missingYear(Int), malformed(file: String) }
// Regions/
struct StateOutlines: Sendable { static func stateCode(latitude: Double, longitude: Double) throws -> String?   // the USPS code of the state whose outline contains the point, else of the nearest within 2 km, else nil (outside the US, a territory, not finite, beyond +-90 or +-180)
                                 // a point on a state line is the east or north state's; Resources/Regions (Census 2025, 1:5,000,000; Tools/regions) is read once, on the first call, and checked whole }
enum StateOutlinesError: Error, Equatable, Sendable { case missing, malformed }
// Costs/
struct CostLeg { init(dayIndex:, distanceMeters: Int, priceMilli: Int? = nil, hasResult: Bool = true)
                 init(dayIndex:, meters: Double, priceMilli: Int? = nil, hasResult: Bool = true) }   // Iter's Leg.meters as it comes
struct LodgingCost { init(dayIndex:, nights:, cents: Int?) }                     // cents = the whole stay; nil = unpriced
struct FuelSettings { MPGBasis {combined, highway, custom(Double?)}; gasPriceMilli: Int?; electricityPriceMilli: Int?
                      static func milli(fromDollars:) -> Int? }                  // rounds: 1.005 -> 1005
enum TripCosts { static func compute(dayCount: Int = 1, legs:, lodging:, vehicle:, fuel:) -> TripCostSummary }
struct TripCostSummary { unit: EnergyUnit?; plugInHybridGasOnly: Bool; legs: [LegCosts]; days: [DayCosts]; totals: TripTotals }
struct LegCosts   { tenthsOfMiles, energyTenths, fuelCents, priceMilli }              // all Int?
struct DayCosts   { tenthsOfMiles, energyTenths, fuelCents: Int?; nights: Int; lodgingCents: Int?; totalCents: Int? }
struct TripTotals { tenthsOfMiles, energyTenths, fuelCents: Int?; lodgingCents: Int; unpricedNights: Int; totalCents: Int?; nights: Int }
// Costs/ again: what Iter's values become (TripCostInputs, ThreeDistances) and what each leg is priced at (FuelPriceResolver)
// CostsText.drivingTotal(minutes:locale:) "52 h 10 min" and drivingTotalSpoken(minutes:) "52 hours 10 minutes": a sum of driving time, never days (R13-1)
struct TripCostInputs { dayCount, calendarNights, nightsWithAStay, unpricedNightsWithAStay, stopOrder: [UUID], daysWithoutStay: [Int], legs: [CostLeg], prices: [LegPrice], lodging: [LodgingCost], vehicle, fuel: FuelSettings, outside: [UUID: Outside],
                        stays: [UUID: StayNights]                                // per stay: firstNight, nights, inTrip, cents (the Day panes' shares summed)
                        var summary: TripCostSummary                              // TripCosts.compute on exactly these
                        func legsPriced(onDay:) -> (priced:, of:)
                        init(layout:, trip:, vehicle:, mpgBasis:, legStates:, stopPrices:, tripPrice:, averages:, isFetching:, now:, pending:, nights: [UUID: Int], cents: [UUID: Int])  // resolves the prices itself
                        static func drives(_ layout) -> [TripDriveItem] }         // the order of legs, prices and TripCostSummary.legs
struct ThreeDistances { fromPrevious, today, fromStart: Int?; unit; previousName, startName: String?; static func make(layout:, legs:, unit:) }
enum FuelPriceResolver { static func resolve(legEnds:, legStates:, stopOrder:, stopPrices:, tripPrice:, averages:, isFetching:, vehicle:, now:) -> [LegPrice]
                         static func groups(of legs: [LegPrice]) -> [SourceLegs]  // each source in use with its price and the legs it prices, as ranges
                         static func sharedSource(of legs: [LegPrice]) -> LegPrice.Source? }   // the one source a level names, else nil
struct LegPrice { priceMilli: Int?; source: Source {fuelStop, trip, regional, pending, none}; skippedForGrade: [SkippedPrice] }
struct StopPrice, RegionalAverage, SkippedPrice, SourceLegs; enum EIAArea; enum FuelRegions { static func areas(stateCode:, grade:) -> [EIAArea] }
enum DistanceUnit { miles, kilometers; init(locale:) }
enum CostsText { distance(miles:kilometers:unit:), energy, money, price(milli:per:), mpg, customMPG, economy, sourceText(now:), sourceParts(now:), gasPrice(legs), sourceRow, nightsInTrip, eiaCredit, legRanges,
                 driveFuel, skippedText, lodgingCaption, legsPriced, threeDistances }  // DESIGN's words; "–" is unknown
```

`nil` is unknown, shown as a dash. A leg with `hasResult == false` has every figure nil, and every day and trip figure that sums it is
nil too, never a partial sum. `days[i]` is day index `i`; `dayCount` (Iter: `Trip.dayCount`) sets the minimum, and a day with no legs
adds up to 0 where the energy is known. A day's fuel needs no trip price when every leg has its own; a trip with no legs needs it to say 0.

## What the numbers are

| Here | Web planner |
|---|---|
| `Vehicle`, `EPAEntry.vehicle()` | SPEC §3.3 car document; EPA-DATA.md (EV mpg is MPGe, never copied; kWh/100 mi rounded to a tenth as `carFromEpa` does) |
| `Energy` in `TripCosts.swift` | §5.3 `fuelModel` (`fuel.js`); `phevGasOnly` is `plugInHybridGasOnly` |
| `roundDiv`, `CostLeg` to `LegCosts` | §5.4 and `stats.js` (integer arithmetic; the code is the contract) |
| `DayCosts`, `TripTotals` | §5.6 `DayPlan`, `Totals`; `sum` is `stats.js` `sum` |
| leaves rounded first, totals are sums of leaves | §1.2 A7; and RP21 (gallons from the shown miles, cost from the shown gallons) |
| `CostLeg.priceMilli` | §11.6 a leg's own price; gas only, as there |

Not ported: the schedule and day grouping (Iter has `TripDays`), station medians and borrowing (§11.6), the `missing` codes. Not here
because Iter owns them: driving time (`drivingShownMinutes`), the trip's number of days (`Trip.dayCount`), and how a vehicle is stored
(touch point T2, a record mapped to and from `Vehicle`; the types here are not `Codable`).

An out-of-range input is unknown, never replaced by a plausible number: an MPG or kWh above 10,000, a price (the trip's or a leg's own)
below 0 or above $10,000 a unit, or a leg with a distance below 0 or beyond a million kilometres or a day outside 0...9,999 is nil, and
so is every day and trip figure that sums it. A stay out of range (a day outside 0...9,999, nights outside 0...10,000, a price beyond
ten billion dollars) is unpriced. The one clamp left is `dayCount`, at 10,000. So no single figure can overflow an `Int`.

## Tests

Swift Testing. The web planner's own code is the oracle: `montana.json` (SPEC §5.10), the rounding edges of its `fuel.test.js`, a
property test over 600 seeded trips against an exact decimal oracle, and `web-differential.json`, 160 seeded trips (43 in the web's
station mode with per-leg prices) that `make-web-differential.mjs` ran through the web `planTrip`, which the Swift test must reproduce.
The EPA tests read the bundled dataset (`Resources/EPA`, 44 years, 50,639 vehicles, packed by `Tools/epa/pack-epa.sh`, its source and the size and
SHA-256 of every file in `MANIFEST.json`); `collation-golden.json` is Node's `Intl.Collator('en', {numeric: true})` order of every make, model and
trim of 2022 to 2024 (`make-collation-golden.mjs`).

## Adapter from Iter's model

`TripCostInputs` is everything `TripCosts.compute` takes, made together from `TripDayLayout` and `Trip`: one `CostLeg` per drive item
(`drivenOnDay`, `leg.meters`; no leg or a pending stop is `hasResult: false`), the prices (resolved inside, for its own vehicle), the lodging, and the `FuelSettings` that match the legs. A gas leg
carries its resolved price and the settings none; an electric vehicle's legs carry none and the settings carry its electricity price, since the
core charges an electric vehicle there. A stay's total is split over its nights (the remainder one cent each to the earliest), each night on the day whose
drive ended at the lodging; every day has a night, the last included, and nights after it are in `outside` and in no day or total. Nights, a stay's price, typed fuel prices
and the vehicle are not in the stored model yet (touch point T2): they come in by stop id. Nothing here stores anything; a distance is Apple
Maps data and only passes through in memory.

Prices (PLAN 2.13.2): `FuelPriceResolver` gives each leg the price he typed at the last fuel stop at or before it, else his trip price, else the
regional average of the most specific EIA area with a figure this week (the newest week of the grade's averages) for the leg's start state (`FuelRegions.areas`), else none, and says which. A typed
price of another grade than the vehicle's is passed over and reported (the leg takes the next order). An average reads "latest available" from day 10 after its Monday (EIA publishes by Wednesday, so the current one is up to day 9); it is used through day 35, not after.

Driving time is Iter's (`BuildValues.drivingShownMinutes`, `BuildRowFactory.swift:44-47`); the cost pane takes it from there.
