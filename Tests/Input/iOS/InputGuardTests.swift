import XCTest

/// The guard and the launch switches, tested without launching anything: a run that could reach the real app or a real library must fail HERE,
/// before any flow launches.
final class InputGuardTests: XCTestCase {
    func testTheRealMacAppIsRefusedByName() {
        XCTAssertThrowsError(try InputApp.check(bundleID: "com.dwjames.iter", arguments: InputApp.arguments())) { error in
            XCTAssertTrue("\(error)".contains("real Mac app"), "the message names the real app: \(error)")
        }
    }

    func testOnlyTheTwoRigBundleIDsAreAllowed() throws {
        try InputApp.check(bundleID: "com.dwjames.iter.ios", arguments: InputApp.arguments())
        try InputApp.check(bundleID: "com.dwjames.iter.render", arguments: InputApp.arguments())
        XCTAssertThrowsError(try InputApp.check(bundleID: "com.apple.Maps", arguments: InputApp.arguments()))
        XCTAssertThrowsError(try InputApp.check(bundleID: "com.dwjames.iter.ios.widgets", arguments: InputApp.arguments()))
    }

    func testEveryLaunchCarriesTheThreeSwitchesAndNoStorePath() {
        let args = InputApp.arguments()
        XCTAssertEqual(args.prefix(6).map { $0 }, ["-IterShell", "new", "-IterInMemoryStore", "YES", "-IterSampleDataEnabled", "YES"])
        XCTAssertFalse(args.contains("-IterStorePath"))
        for scenario in [InputApp.Scenario.montana, .canyon, .canyonToday] {
            let a = InputApp.arguments(scenario)
            XCTAssertEqual(a.prefix(6).map { $0 }, ["-IterShell", "new", "-IterInMemoryStore", "YES", "-IterSampleDataEnabled", "YES"], "\(scenario.name)")
            XCTAssertTrue(a.contains("-IterNow") && a.contains("-IterLocation"), "\(scenario.name) fixes the clock and the location")
            XCTAssertNoThrow(try InputApp.check(bundleID: "com.dwjames.iter.ios", arguments: a))
        }
    }

    func testALaunchWithoutTheInMemorySwitchOrWithAStorePathIsRefused() {
        XCTAssertThrowsError(try InputApp.check(bundleID: "com.dwjames.iter.ios", arguments: ["-IterShell", "new"]))
        XCTAssertThrowsError(try InputApp.check(bundleID: "com.dwjames.iter.ios", arguments: ["-IterInMemoryStore", "NO"]))
        XCTAssertThrowsError(try InputApp.check(bundleID: "com.dwjames.iter.ios", arguments: InputApp.arguments(.montana, extra: ["-IterStorePath", "/tmp/x"])))
        XCTAssertThrowsError(try InputApp.check(bundleID: "com.dwjames.iter.ios", arguments: InputApp.arguments(), environment: ["ITER_STOREPATH": "/tmp/x"]))
    }
}
