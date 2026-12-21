import IterCosts

/// The web fixture's Camry: 28 city, 39 highway, 32 combined.
let camry = Vehicle(name: "Camry", kind: .gas, cityMPG: 28, highwayMPG: 39, combinedMPG: 32)
/// The web fixture's EV: 25.0 kWh per 100 miles. EPA would call its efficiency 132 MPGe; that must never reach a cost.
let testEV = Vehicle(name: "EV", kind: .electric, cityMPG: 138, highwayMPG: 126, combinedMPG: 132, kWhPer100Miles: 25.0)
let gas3098 = FuelSettings(gasPriceMilli: 3098)

func compute(_ legs: [CostLeg], lodging: [LodgingCost] = [], vehicle: Vehicle? = camry, fuel: FuelSettings = gas3098, dayCount: Int = 1) -> TripCostSummary {
    TripCosts.compute(dayCount: dayCount, legs: legs, lodging: lodging, vehicle: vehicle, fuel: fuel)
}

/// The figures of one leg of `meters` on day 0.
func oneLeg(meters: Int, price: Int? = nil, vehicle: Vehicle? = camry, fuel: FuelSettings = gas3098) -> LegCosts {
    compute([CostLeg(dayIndex: 0, distanceMeters: meters, priceMilli: price)], vehicle: vehicle, fuel: fuel).legs[0]
}
