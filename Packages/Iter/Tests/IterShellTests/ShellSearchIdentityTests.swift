import Foundation
import Testing
import IterFeatures
import IterScreens
@testable import IterShell

/// Which search the results belong to: the identity the shells give the map session with each framing request.
@MainActor
@Suite("Shell2, search identity") struct ShellSearchIdentityTests {
    static let query = "viewpoints near Canyonlands"

    private func wait(_ limit: Duration = .seconds(30), _ condition: @MainActor () -> Bool) async -> Bool {
        let end = ContinuousClock.now + limit
        while ContinuousClock.now < end, !condition() { try? await Task.sleep(for: .milliseconds(10)) }
        return condition()
    }

    @Test func eachQueryIsASearchOfItsOwnAndItsResultsShareIt() async throws {
        let shell = try ShellFixture.shell(["-IterPanel", "results", "-IterFindQuery", Self.query])
        let find = shell.models.find
        let first = find.searchIdentity
        #expect(await wait { find.phase == .finished && !find.rows.isEmpty })
        #expect(find.searchIdentity == first, "the results arriving do not make a new search")
        find.text = Self.query
        find.submit()   // the same words again are a new query
        #expect(find.searchIdentity != first)
        let second = find.searchIdentity
        #expect(await wait { find.phase == .finished && !find.rows.isEmpty })
        #expect(find.searchIdentity == second)
    }
}
