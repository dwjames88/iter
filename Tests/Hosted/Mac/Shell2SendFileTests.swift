import AppKit
import Foundation
import Testing
import IterFeatures
import IterStore
@testable import Iter

/// The files that leave the Mac app (A62 (10) (b) and (c); R18-8): the send file's folder is removed when the share ends, whichever way it ends,
/// and the whole-library file says what it holds before he sends it. Scratch folders only: no test lists or writes the real temporary folder,
/// and none offers a file to AirDrop (the window's offer is replaced by one that shows nothing). The save panel and the AirDrop picker
/// themselves cannot be read headless: hand-checks, not run.
@MainActor
@Suite("Send and export (Mac)", .serialized) struct Shell2SendFileTests {
    static let line = "Includes booking links, confirmation numbers and stay notes."

    static func scratch() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("iter-send-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func window(sending to: URL? = nil) throws -> (WindowShell, URL, Sent) {
        let directory = try to ?? scratch()
        let window = WindowShell(shell: try makeShell(seed: true))
        window.sendFileDirectory = directory
        let sent = Sent()
        window.offerSendFile = { sent.urls.append($0) }
        return (window, directory, sent)
    }

    @MainActor final class Sent { var urls: [URL] = [] }

    static func sendFolders(in directory: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []).filter { $0.hasPrefix("IterSend-") }
    }

    // MARK: Export Library…: the line is in the save panel for the library only

    @Test func theSaveMessageIsTheLineForTheLibraryExportAndNothingForATripsOrAfterACancel() throws {
        let (window, _, _) = try Self.window()
        #expect(window.exportDialogMessage == nil, "no export, no message")
        window.exportLibrary()
        #expect(window.showsExporter && window.exportDialogMessage == Self.line, "the library's save panel says what the file holds")
        window.finishExport(.failure(CocoaError(.userCancelled)))
        #expect(window.exportDialogMessage == nil, "a cancelled library export leaves nothing behind")
        guard let trip = window.library.trips.first else { Issue.record("the sample has a trip"); return }
        window.navigator.open(.trip(trip.id))
        window.exportCurrentTrip()
        #expect(window.showsExporter && window.exportDialogMessage == nil, "a trip's export after a cancelled library export shows no message")
        window.finishExport(.success(URL(fileURLWithPath: "/dev/null")))
        #expect(window.exportDialogMessage == nil)
        window.exportLibrary()
        window.exportCurrentTrip()
        #expect(window.exportDialogMessage == nil, "a trip's export replaces a library export that was never finished")
    }

    @Test func theExportItselfIsUnchangedByTheMessage() throws {
        let (window, _, _) = try Self.window()
        window.exportLibrary()
        #expect(window.exportName == "Iter Library" && window.exportDocument != nil && window.notice == nil)
        window.finishExport(.failure(CocoaError(.fileWriteNoPermission)))
        #expect(window.exportDocument == nil, "the document is let go at the end, as before")
        guard case .exportFailed? = window.notice else { Issue.record("a failed export still says so"); return }
        guard let trip = window.library.trips.first else { return }
        window.notice = nil
        window.navigator.open(.trip(trip.id))
        window.exportCurrentTrip()
        #expect(window.exportName == (ITERFileInfo.suggestedFileName(forTripNamed: trip.name) as NSString).deletingPathExtension)
        #expect(window.exportDocument != nil && window.notice == nil)
    }

    // MARK: Send Library to iPhone…: asks first, writes only after Send

    @Test func sendLibraryAsksFirstAndCancelWritesNothing() throws {
        let (window, directory, sent) = try Self.window()
        window.sendLibraryToIPhone()
        #expect(window.showsSendLibraryConfirmation, "the alert is asked for")
        #expect(Self.sendFolders(in: directory).isEmpty && sent.urls.isEmpty, "and nothing is written before Send")
        window.showsSendLibraryConfirmation = false   // Cancel: the alert's own dismissal
        #expect(Self.sendFolders(in: directory).isEmpty && sent.urls.isEmpty, "Cancel writes no IterSend folder")
    }

    @Test func sendWritesTheLibraryFileOnceAndOffersIt() throws {
        let (window, directory, sent) = try Self.window()
        window.sendLibraryToIPhone()
        window.confirmSendLibraryToIPhone()
        #expect(!window.showsSendLibraryConfirmation)
        let url = try #require(sent.urls.first)
        #expect(sent.urls.count == 1 && FileManager.default.fileExists(atPath: url.path))
        #expect(url.deletingLastPathComponent().deletingLastPathComponent().standardizedFileURL == directory.standardizedFileURL)
        #expect(Self.sendFolders(in: directory).count == 1)
    }

    @Test func theSendFolderIsGoneAfterTheShareSucceedsFailsOrIsCancelled() throws {
        let service = try #require(NSSharingService(named: .sendViaAirDrop))
        let (window, directory, _) = try Self.window()
        let endings: [(String, (SendFileCleanup) -> Void)] = [
            ("shared", { $0.sharingService(service, didShareItems: []) }),
            ("failed", { $0.sharingService(service, didFailToShareItems: [], error: CocoaError(.fileWriteUnknown)) }),
            ("cancelled", { $0.sharingService(service, didFailToShareItems: [], error: CocoaError(.userCancelled)) }),
        ]
        for (label, end) in endings {
            let url = try SendFile.library(window.library, in: directory)
            let cleanup = window.trackSend(url)
            #expect(FileManager.default.fileExists(atPath: url.path), "\(label)")
            #expect(window.activeSends.count == 1, "\(label): held until it ends")
            end(cleanup)
            #expect(!FileManager.default.fileExists(atPath: url.path) && Self.sendFolders(in: directory).isEmpty, "\(label): the folder is gone")
            #expect(window.activeSends.isEmpty, "\(label): and no longer held")
            end(cleanup)   // reported twice: removes nothing, throws nothing
        }
    }

    @Test func aSingleTripsSendAsksNothingAndHasNoLibraryLine() throws {
        let (window, directory, sent) = try Self.window()
        guard let trip = window.library.trips.first else { return }
        window.navigator.open(.trip(trip.id))
        window.sendCurrentTripToIPhone()
        #expect(!window.showsSendLibraryConfirmation, "no alert for one trip")
        #expect(sent.urls.count == 1 && Self.sendFolders(in: directory).count == 1)
        #expect(window.exportDialogMessage == nil)
    }
}
