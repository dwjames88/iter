import Testing
import IterCosts
import IterModel
@testable import IterTripAI

// The chips: no chip that searches nothing, the open sources only when the host passes a discovery engine, the role is the chip he
// searched for, and EV Chargers is its own chip (DESIGN 2.1).

@Suite struct AlongKinds {
    /// On OS 26 with no open sources and no electric vehicle: no Rest Areas, Viewpoints or EV Chargers chip; with the open sources,
    /// Viewpoints; with an electric vehicle in the Garage, EV Chargers; on 27 with both, all nine in DESIGN 2.1's order.
    @Test func aChipThatWouldSearchNothingIsNotOffered() {
        let offered = { (os27: Bool, open: Bool, electric: Bool) in
            AlongKind.allCases.filter { $0.isOffered(os27: os27, openSources: open, garageHasElectric: electric) }
        }
        #expect(offered(false, false, false) == [.fuel, .food, .lodging, .sights, .parks, .photo])
        #expect(offered(false, true, false) == [.fuel, .food, .lodging, .sights, .viewpoints, .parks, .photo])
        #expect(offered(false, false, true) == [.fuel, .food, .lodging, .sights, .parks, .evChargers, .photo])
        #expect(offered(true, false, true) == AlongKind.allCases)
        #expect(AlongKind.allCases == [.fuel, .food, .lodging, .sights, .viewpoints, .parks, .restAreas, .evChargers, .photo])
    }

    /// One Apple request per chip per tile, with OS 27's categories only on 27. Fuel is fuel stations for any trip; chargers are only
    /// the EV Chargers chip's. Viewpoints asks Apple only on 27 (on 26 it is the open sources' alone, so it adds no Apple request).
    @Test func theRequestGroupsAndTheirCategories() {
        let on26 = AlongKind.requestGroups([.photo, .evChargers, .fuel, .viewpoints, .sights], os27: false, openSources: true,
                                           garageHasElectric: true)
        #expect(on26.map(\.kind) == [.fuel, .sights, .evChargers, .photo])
        #expect(on26[0].categories == [.gasStation] && on26[1].categories == [.landmark, .museum, .nationalMonument])
        #expect(on26[2].categories == [.evCharger])
        #expect(on26.flatMap(\.categories).allSatisfy { !$0.requiresOS27 })
        let noElectric = AlongKind.requestGroups([.fuel, .evChargers], os27: true, openSources: false, garageHasElectric: false)
        #expect(noElectric.map(\.kind) == [.fuel] && noElectric[0].categories == [.gasStation])
        let on27 = AlongKind.requestGroups([.restAreas, .viewpoints, .sights], os27: true, openSources: false, garageHasElectric: false)
        #expect(on27.map(\.kind) == [.sights, .viewpoints, .restAreas] && on27[0].categories.last == .visitorCenter)
        #expect(AlongKind.requestGroups([.restAreas, .viewpoints], os27: false, openSources: false, garageHasElectric: true).isEmpty)
        #expect(AlongKind.photo.asksOpenSources(true) && !AlongKind.photo.asksOpenSources(false) && !AlongKind.fuel.asksOpenSources(true))
    }

    /// The role a stop added from each chip stores, one to one whatever the trip's vehicle: StopRole's raw values ("charge" is
    /// `StopRole.charge`); and the kind each adds.
    @Test func theRoleIsTheChipHeSearchedFor() {
        #expect(AlongKind.allCases.map(\.stopRoleRawValue)
                == ["fuel", "food", "lodging", "sight", "photo", "sight", "rest", "charge", "photo"])
        #expect(AlongKind.allCases.map(\.addedStopKind)
                == [.waypoint, .waypoint, .lodging, .waypoint, .light, .waypoint, .waypoint, .waypoint, .light])
    }
}

/// Two roles, Fuel and Charge, one to one with the chips whatever the trip's
/// vehicle; a stop refills this trip exactly when its `refill` equals the trip's `RefillKind`.
@Suite struct AlongStoredRole {
    @Test func aFuelStopIsFuelWhateverTheVehicle() {
        #expect(AlongKind.fuel.stopRoleRawValue == "fuel" && AlongKind.fuel.refill == .fuel)
        #expect(RefillKind.allCases.map { AlongKind.fuel.refill == $0 } == [true, false])
    }

    @Test func aChargerIsChargeWhateverTheVehicle() {
        #expect(AlongKind.evChargers.stopRoleRawValue == "charge" && AlongKind.evChargers.refill == .charge)
        #expect(RefillKind.allCases.map { AlongKind.evChargers.refill == $0 } == [false, true])
    }

    @Test func noOtherChipRefillsAnything() {
        #expect(AlongKind.allCases.filter { $0.refill != nil } == [.fuel, .evChargers])
    }
}
