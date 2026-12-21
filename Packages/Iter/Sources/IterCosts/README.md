# IterCosts

Pure trip-cost logic ported from the web road-trip planner (`Roadtrip-Planner`): vehicles, EPA fuel economy, fuel and lodging cost, and
per-leg, per-day and trip figures. One target, `IterCosts` (this folder), with `Garage/` (vehicles, the EPA
lookup) and `Costs/` (the arithmetic); tests in `Tests/IterCostsTests`. No library product: other targets depend on it by name. Foundation only, no other Iter target, no UI, MapKit, network or
storage. US units only in v1; a distance is tenths of a mile (RULINGS-road-trip RP21).

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
cd Packages/Iter && swift test -j 2 --filter IterCostsTests
# once, against the full dataset (expects 50,639 entries):
EPA_FULL_DIR=~/Developer/Active/Roadtrip-Planner/public/data/epa swift test -j 2 --filter EPACatalogTests
```

## API

```swift
// Garage/
struct Vehicle: Hashable, Sendable, Identifiable      // Kind {gas, diesel, hybrid, plugInHybrid, electric}, FuelGrade: String raw values
  // id, name, year, make, model, trim, kind, fuelGrade, cityMPG, highwayMPG, combinedMPG (never MPGe),
  // kWhPer100Miles, rangeMiles, tankGallons, epaID (nil = manual vehicle)
struct EPAEntry: Hashable, Sendable, Identifiable     // one dataset row + year/make/model; func vehicle(id:) -> Vehicle
actor EPACatalog { init(directory: URL)               // the web dataset as is: years.json + {year}.json, one year read lazily and kept
  func years() throws -> [Int]; func makes(year:) throws -> [String]
  func models(year:make:) throws -> [String]; func trims(year:make:model:) throws -> [EPAEntry] }
enum EPACatalogError: Error, Equatable { case missingYear(Int), malformed(file: String) }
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
The EPA tests use `years.json` and the 2022 to 2024 files only; `collation-golden.json` is Node's `Intl.Collator('en', {numeric: true})`
order of every make, model and trim in them (`make-collation-golden.mjs`). Nothing in the full dataset is bundled in the app.

## Adapter from Iter's model (not written)

| Needed | Iter | Where |
|---|---|---|
| `CostLeg.meters` | `Leg.meters: Double` of a drive item's `leg` (nil leg: `hasResult: false`; `Leg.isEstimate` is a straight-line guess, the adapter decides if it counts) | `IterModel/Driving.swift:8`; `IterPlan/Builder/TripDayLayout.swift:16` (`TripDriveItem.leg`) |
| `CostLeg.dayIndex` | `TripDriveItem.drivenOnDay` | `TripDayLayout.swift:30` |
| `dayCount:` | `Trip.dayCount` | `IterModel/Trip.swift:82` |
| `LodgingCost.dayIndex` | `OvernightBoundary.afterDay` | `TripDayLayout.swift:73` |
| `LodgingCost.nights`, `cents`; `Vehicle`; prices | **not in the model yet** (touch point T2) | |

Driving time is Iter's (`BuildValues.drivingShownMinutes`, `BuildRowFactory.swift:44-47`); the cost pane takes it from there.
