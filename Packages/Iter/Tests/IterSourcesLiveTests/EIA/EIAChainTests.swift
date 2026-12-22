import Testing
import IterCosts
import IterSources
@testable import IterSourcesLive

/// The cost code's area chain against the saved real files, as this layer's parser reads them. For every
/// grade, each of the 50 states and DC lands only on series the grade's file carries, and every series the file carries is
/// reached by some state: the chain names no series EIA does not publish for that grade and misses none.
@Suite("EIA area chain against the real files")
struct EIAChainTests {
    static let states = ["AL", "AK", "AZ", "AR", "CA", "CO", "CT", "DE", "DC", "FL", "GA", "HI", "ID", "IL", "IN", "IA", "KS", "KY", "LA",
                         "ME", "MD", "MA", "MI", "MN", "MS", "MO", "MT", "NE", "NV", "NH", "NJ", "NM", "NY", "NC", "ND", "OH", "OK", "OR",
                         "PA", "RI", "SC", "SD", "TN", "TX", "UT", "VT", "VA", "WA", "WV", "WI", "WY"]

    @Test(arguments: FuelPriceGrade.allCases)
    func everyStateLandsOnlyOnSeriesTheRealFileCarries(_ grade: FuelPriceGrade) throws {
        let file = switch grade {
        case .regular, .diesel: EIAFixture.rss
        case .midgrade: EIAFixture.midgradeTable
        case .premium: EIAFixture.premiumTable
        }
        let parsed = try EIAFixture.prices(file, grade)
        let carried = Set(parsed.filter { $0.grade == grade }.map(\.area.rawValue))
        let costGrade = try #require(Vehicle.FuelGrade(rawValue: grade.rawValue))
        #expect(Self.states.count == 51 && Set(Self.states).count == 51)
        var reached: Set<String> = []
        for state in Self.states {
            let chain = FuelRegions.areas(stateCode: state, grade: costGrade).map(\.rawValue)
            #expect(!chain.isEmpty && chain.allSatisfy(carried.contains), "\(grade) \(state): \(chain)")
            reached.formUnion(chain)
        }
        #expect(reached == carried, "\(grade)")
    }
}
