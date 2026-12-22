import Foundation
import Testing
@testable import IterShell

/// The two lines the render copy prints for the scripts (`scripts/shot-mac.sh`, `scripts/smoke-mac.sh`): the ready line's detail says
/// ` timeout=1` when its deadline passed with the content not ready, and a smoke run says it is exiting cleanly just before it quits.
@Suite("Shell2 ready line") struct Shell2ReadyLineTests {
    @Test func aReadyLineCarriesTheFiguresAndNoTimeoutWhenTheContentCame() {
        let detail = Shell2ReadyLine.detail(panel: "results", trips: 3, results: 12, timedOut: false)
        #expect(detail == "panel=results trips=3 results=12")
        #expect(!detail.contains(" timeout="))
    }

    @Test func aReadyLineThatTimedOutSaysSoWithTheWordTheScriptsRefuse() {
        let detail = Shell2ReadyLine.detail(panel: "place", trips: 0, results: 0, timedOut: true)
        #expect(detail == "panel=place trips=0 results=0 timeout=1")
        #expect(detail.contains(" timeout="), "scripts/shot-mac.sh refuses a ready line that contains \" timeout=\"")
    }

    @Test func theDetailIsOneShapeEitherWay() throws {
        let shape = try Regex(#"^panel=\S+ trips=\d+ results=\d+( timeout=1)?$"#)
        for timedOut in [false, true] {
            #expect(Shell2ReadyLine.detail(panel: "home", trips: 1, results: 0, timedOut: timedOut).wholeMatch(of: shape) != nil)
        }
    }

    @Test func theCleanExitLineIsInTheSmokeLineForm() {
        #expect(Shell2ReadyLine.cleanExit == "smoke: exit clean")
        #expect(Shell2ReadyLine.cleanExit.hasPrefix("smoke: "), "the form SmokeRun.emit prints: smoke: <word> …")
        #expect(!Shell2ReadyLine.cleanExit.contains("\n"))
    }
}
