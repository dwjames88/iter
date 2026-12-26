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

    /// Flows 9a and 9b launch the app with NO `-IterShell` argument, and with `-IterShell old`. This is what makes the omission real: the argument list a launch hands to the process carries
    /// no `-IterShell` (and no stray `new` that a later switch could pair with), the other switches are all still there, and a launch that tries to sneak the switch in through `extra` is refused.
    /// (The same fact one level lower, in the app's own process: the hold's watcher records the running app's command line from `ps`, see TESTING-INPUT.md, flow 9.)
    func testAnOmittedShellSwitchIsReallyOmittedAndTheOldOneIsNamed() {
        for scenario in [InputApp.Scenario.montana, .canyon, .canyonToday] {
            let omitted = InputApp.arguments(scenario, shell: .omitted)
            XCTAssertFalse(omitted.contains("-IterShell"), "\(scenario.name): no -IterShell")
            XCTAssertFalse(omitted.contains("new") || omitted.contains("old"), "\(scenario.name): no shell value either")
            XCTAssertEqual(omitted.prefix(4).map { $0 }, ["-IterInMemoryStore", "YES", "-IterSampleDataEnabled", "YES"], "\(scenario.name): the rest is unchanged")
            XCTAssertNoThrow(try InputApp.check(bundleID: "com.dwjames.iter.ios", arguments: omitted))
            let old = InputApp.arguments(scenario, shell: .old)
            XCTAssertEqual(old.prefix(2).map { $0 }, ["-IterShell", "old"], "\(scenario.name)")
            XCTAssertEqual(Array(old.dropFirst(2)), omitted, "\(scenario.name): old differs from omitted by the two shell arguments only")
        }
        XCTAssertThrowsError(try InputApp.checkShellSwitch(.omitted, arguments: InputApp.arguments(.canyon, shell: .omitted, extra: ["-IterShell", "new"])), "a launch that omits the shell switch and carries it in `extra`")
        XCTAssertNoThrow(try InputApp.checkShellSwitch(.omitted, arguments: InputApp.arguments(.canyon, shell: .omitted)))
    }

    func testALaunchWithoutTheInMemorySwitchOrWithAStorePathIsRefused() {
        XCTAssertThrowsError(try InputApp.check(bundleID: "com.dwjames.iter.ios", arguments: ["-IterShell", "new"]))
        XCTAssertThrowsError(try InputApp.check(bundleID: "com.dwjames.iter.ios", arguments: ["-IterInMemoryStore", "NO"]))
        XCTAssertThrowsError(try InputApp.check(bundleID: "com.dwjames.iter.ios", arguments: InputApp.arguments(.montana, extra: ["-IterStorePath", "/tmp/x"])))
        XCTAssertThrowsError(try InputApp.check(bundleID: "com.dwjames.iter.ios", arguments: InputApp.arguments(), environment: ["ITER_STOREPATH": "/tmp/x"]))
    }
}
