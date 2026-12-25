import Foundation
import Testing
import IterFeatures
import IterModel
import IterScreens
@testable import IterShell

/// The line under the Mac window's title while a trip is open.
@MainActor
@Suite("Trip subtitle", .serialized) struct TripSubtitleTests {
    let us = Locale(identifier: "en_US")

    @Test func itCarriesTheDatesTheDaysAndTheMiles() throws {
        let shell = try ShellFixture.shell(["-IterPanel", "trip"])
        defer { shell.navigator.closeTrip() }
        let trip = try #require(shell.navigator.split.trip)
        let build = shell.models.buildModel(for: trip)
        let header = try #require(build.header)
        let today = shell.models.library.today
        let done = TripSubtitle.text(header, isLoadingDrives: false, today: today, locale: us)
        let parts = done.components(separatedBy: " · ")
        #expect(parts.count == 3, "dates, days and distance: \(done)")
        #expect(parts[1] == "\(header.dayCount) days", "\(done)")
        #expect(parts[2].hasSuffix(" mi") || parts[2] == "–", "\(done)")
    }

    @Test func whileDrivesLoadItHasNoDistanceInsteadOfAWrongOne() throws {
        let shell = try ShellFixture.shell(["-IterPanel", "trip"])
        defer { shell.navigator.closeTrip() }
        let trip = try #require(shell.navigator.split.trip)
        let header = try #require(shell.models.buildModel(for: trip).header)
        let text = TripSubtitle.text(header, isLoadingDrives: true, today: shell.models.library.today, locale: us)
        #expect(text.components(separatedBy: " · ").count == 2, "\(text)")
    }
}
