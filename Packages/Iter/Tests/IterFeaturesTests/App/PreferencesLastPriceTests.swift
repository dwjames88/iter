import Foundation
import Testing
import IterFeatures

/// The last prices he typed stay on the device: a second reader of the same defaults sees them, and a cleared one is removed.
@MainActor
@Suite struct PreferencesLastPriceTests {
    @Test func theLastPricesAreReadBackAndAClearedOneIsRemoved() throws {
        let name = "iter.test.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let first = Preferences(defaults: defaults)
        #expect(first.lastGasPriceMilli == nil && first.lastElectricityPriceMilli == nil)
        first.lastGasPriceMilli = 3_199
        first.lastElectricityPriceMilli = 160
        let second = Preferences(defaults: try #require(UserDefaults(suiteName: name)))
        #expect(second.lastGasPriceMilli == 3_199 && second.lastElectricityPriceMilli == 160)
        second.lastGasPriceMilli = nil
        #expect(defaults.object(forKey: Preferences.Keys.lastGasPriceMilli) == nil)
        #expect(defaults.object(forKey: Preferences.Keys.lastElectricityPriceMilli) as? Int == 160)
        #expect(Preferences(defaults: defaults).lastGasPriceMilli == nil)
    }
}
