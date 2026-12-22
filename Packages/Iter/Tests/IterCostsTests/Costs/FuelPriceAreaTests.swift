import Testing
import IterCosts

/// PLAN 2.13.4 case H and DESIGN 6.6: which EIA series stand for a state, per grade, and what EIA calls each. The sets and names below are
/// what EIA's real files carry (fetched 2026-12-21, the week of 2026-12-14), read by `wp2/eia-areas.mjs`, a script of this package:
/// - gas_diesel_rss.xml, SHA-256 216820d1ffeed5421add4ca6f695cf8d95348c1926db475e3288cc7be8c94e55: regular (U.S., 9 regions, 9 states, 10 cities) and diesel (U.S., 9 regions, California);
/// - pet_pri_gnd_a_epmm_pte_dpgal_w.htm, SHA-256 82603d8bb3e3debf28e2caa1933935bb0af63205a5381861d6c607d2cbf8fd13: midgrade, the same 19 areas;
/// - pet_pri_gnd_a_epmp_pte_dpgal_w.htm, SHA-256 9aa0813af131b08728bb7fa1c8ebf4ef3a9db48c4df9fc24b6c7a0aafa02f48a: premium, the same 19 areas.
/// The source layer's tests pin the same lists against its parser; the two agree through them. (Cities are not areas of ours.)
@Suite struct FuelPriceAreaTests {
    let gasoline: Set<EIAArea> = [.us, .padd1, .padd1A, .padd1B, .padd1C, .padd2, .padd3, .padd4, .padd5, .westCoastLessCalifornia,
                                  .california, .colorado, .florida, .massachusetts, .minnesota, .newYork, .ohio, .texas, .washington]
    let diesel: Set<EIAArea> = [.us, .padd1, .padd1A, .padd1B, .padd1C, .padd2, .padd3, .padd4, .padd5, .westCoastLessCalifornia, .california]
    let states = ["AL", "AK", "AZ", "AR", "CA", "CO", "CT", "DE", "DC", "FL", "GA", "HI", "ID", "IL", "IN", "IA", "KS", "KY", "LA", "ME", "MD", "MA",
                  "MI", "MN", "MS", "MO", "MT", "NE", "NV", "NH", "NJ", "NM", "NY", "NC", "ND", "OH", "OK", "OR", "PA", "RI", "SC", "SD", "TN", "TX",
                  "UT", "VT", "VA", "WA", "WV", "WI", "WY"]

    func areas(_ state: String?, _ grade: Vehicle.FuelGrade = .regular) -> [EIAArea] { FuelRegions.areas(stateCode: state, grade: grade) }

    @Test func caseH_gasolineStatesWithAndWithoutTheirOwnSeries() {
        #expect(areas("MT") == [.padd4, .us] as [EIAArea])
        #expect(areas("ID") == [.padd4, .us] as [EIAArea])
        #expect(areas("WA") == [.washington, .westCoastLessCalifornia, .padd5, .us] as [EIAArea])
        #expect(areas("CO") == [.colorado, .padd4, .us] as [EIAArea])
        #expect(areas("NV") == [.westCoastLessCalifornia, .padd5, .us] as [EIAArea])
        #expect(areas("OR") == [.westCoastLessCalifornia, .padd5, .us] as [EIAArea])
        #expect(areas("CA") == [.california, .padd5, .us] as [EIAArea])
        // The sub-PADDs of the East Coast sit between the state and its PADD.
        #expect(areas("NY") == [.newYork, .padd1B, .padd1, .us] as [EIAArea])
        #expect(areas("MA") == [.massachusetts, .padd1A, .padd1, .us] as [EIAArea])
        #expect(areas("FL") == [.florida, .padd1C, .padd1, .us] as [EIAArea])
        #expect(areas("GA") == [.padd1C, .padd1, .us] as [EIAArea])
        #expect(areas("TX") == [.texas, .padd3, .us] as [EIAArea])
        #expect(areas("OH") == [.ohio, .padd2, .us] as [EIAArea])
        #expect(areas("mt") == areas("MT"))
    }

    @Test func caseH_midgradeAndPremiumFollowRegular() {
        #expect(areas("WA", .midgrade) == areas("WA") && areas("WA", .premium) == areas("WA"))
    }

    @Test func caseH_dieselHasTheCaliforniaStateSeriesAndNoOther() {
        #expect(areas("CA", .diesel) == [.california, .padd5, .us] as [EIAArea])
        #expect(areas("WA", .diesel) == [.westCoastLessCalifornia, .padd5, .us] as [EIAArea])
        #expect(areas("CO", .diesel) == [.padd4, .us] as [EIAArea])
        #expect(areas("NY", .diesel) == [.padd1B, .padd1, .us] as [EIAArea])
        #expect(areas("MA", .diesel) == [.padd1A, .padd1, .us] as [EIAArea])
        #expect(areas("FL", .diesel) == [.padd1C, .padd1, .us] as [EIAArea])
        #expect(areas("TX", .diesel) == [.padd3, .us] as [EIAArea])
    }

    @Test func caseH_noStateCodeOrNoWeeklySeriesGivesNothing() {
        #expect(areas(nil).isEmpty)
        #expect(areas("MT", .electricity).isEmpty)
        // A code that is not one of the 51 gets none either: never the U.S. average, or another region's, for a place that is not known.
        #expect(areas("PR").isEmpty && areas("").isEmpty && areas("Montana").isEmpty)
    }

    @Test func everyStateOfEveryGradeLandsOnASeriesTheRealFilesCarry() throws {
        #expect(states.count == 51 && Set(states).count == 51)
        let padds: Set<EIAArea> = [.padd1, .padd2, .padd3, .padd4, .padd5]
        let steps: [Vehicle.FuelGrade: [String: Int]] = [
            .regular: ["state": 9, "sub-region": 20, "PADD": 22], .midgrade: ["state": 9, "sub-region": 20, "PADD": 22],
            .premium: ["state": 9, "sub-region": 20, "PADD": 22], .diesel: ["state": 1, "sub-region": 24, "PADD": 26]]
        let carried: [Vehicle.FuelGrade: Set<EIAArea>] = [.regular: gasoline, .midgrade: gasoline, .premium: gasoline, .diesel: diesel]
        for grade in [Vehicle.FuelGrade.regular, .midgrade, .premium, .diesel] {
            let files = try #require(carried[grade])
            var landed: [String: Int] = [:]
            var reached: Set<EIAArea> = []
            for state in states {
                let chain = areas(state, grade)
                // Only series the files carry, one PADD and then the U.S. last; the first is the step it lands on.
                #expect(chain.allSatisfy(files.contains) && chain.last == .us && chain.filter(padds.contains).count == 1 && Set(chain).count == chain.count, "\(grade) \(state)")
                guard let first = chain.first else { continue }
                let step = switch first {
                case .us: "U.S."
                case .padd1, .padd2, .padd3, .padd4, .padd5: "PADD"
                case .padd1A, .padd1B, .padd1C, .westCoastLessCalifornia: "sub-region"
                default: "state"
                }
                landed[step, default: 0] += 1
                reached.formUnion(chain)
            }
            #expect(landed == steps[grade], "\(grade)")
            // Every series of the files is the first or a later step of some state: the table has no series the files lack and misses none.
            #expect(reached == files, "\(grade)")
        }
    }

    @Test func theNamesAreEIAsOwnForEachSeries() {
        let names: [EIAArea: String] = [
            .us: "U.S.", .padd1: "East Coast", .padd1A: "New England", .padd1B: "Central Atlantic", .padd1C: "Lower Atlantic", .padd2: "Midwest",
            .padd3: "Gulf Coast", .padd4: "Rocky Mountain", .padd5: "West Coast", .westCoastLessCalifornia: "West Coast less California",
            .california: "California", .colorado: "Colorado", .florida: "Florida", .massachusetts: "Massachusetts", .minnesota: "Minnesota",
            .newYork: "New York", .ohio: "Ohio", .texas: "Texas", .washington: "Washington"]
        #expect(names.count == 19 && EIAArea.allCases.count == 19)
        for area in EIAArea.allCases { #expect(area.name == names[area], "\(area)") }
    }

    @Test func theRawStringsAreTheContractWithTheSourceLayer() {
        let raw = EIAArea.allCases.map(\.rawValue)
        let expected = ["us", "padd1", "padd1A", "padd1B", "padd1C", "padd2", "padd3", "padd4", "padd5", "westCoastLessCalifornia",
                        "CA", "CO", "FL", "MA", "MN", "NY", "OH", "TX", "WA"]
        #expect(raw == expected)
        #expect(Vehicle.FuelGrade.allCases.map(\.rawValue) == ["regular", "midgrade", "premium", "diesel", "electricity"])
    }
}
