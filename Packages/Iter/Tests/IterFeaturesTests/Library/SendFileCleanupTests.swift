import Foundation
import Testing
import IterModel
@testable import IterFeatures

/// The send file is removed when the share ends, and what a crash left behind is swept at launch (A62 (10) (b); V6-RULINGS 17 and 23). Only
/// scratch folders: no test lists, reads or writes the real temporary folder.
@MainActor
@Suite("Send file cleanup") struct SendFileCleanupTests {
    static func scratch() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "iter-sendfile-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func file() -> ExportedLibrary { ExportedLibrary(data: Data("a library".utf8), suggestedFileName: "Iter Library.iter") }

    static func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    /// A send folder as `write` makes it, with its creation date set `age` seconds before `now`.
    static func leftover(in directory: URL, age: TimeInterval, now: Date) throws -> URL {
        let url = try SendFile.write(file(), in: directory)
        let folder = url.deletingLastPathComponent()
        try FileManager.default.setAttributes([.creationDate: now.addingTimeInterval(-age)], ofItemAtPath: folder.path)
        return folder
    }

    // MARK: Removed when the share ends

    @Test func removeDeletesTheOneFolderThatHoldsTheFileAndNothingElse() throws {
        let directory = try Self.scratch()
        let sent = try SendFile.write(Self.file(), in: directory)
        let other = try SendFile.write(Self.file(), in: directory)   // another share in progress
        #expect(Self.exists(sent))
        #expect(SendFile.remove(sent))
        #expect(!Self.exists(sent) && !Self.exists(sent.deletingLastPathComponent()), "the file and its folder are gone")
        #expect(Self.exists(other), "another share's folder stays")
        #expect(Self.exists(directory), "and so does the folder it was in")
    }

    @Test func removeTakesNothingThatIsNotASendFolder() throws {
        let directory = try Self.scratch()
        let plain = directory.appending(path: "Documents", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: plain, withIntermediateDirectories: true)
        let precious = plain.appending(path: "Iter Library.iter")
        try Data("mine".utf8).write(to: precious)
        #expect(!SendFile.remove(precious))
        #expect(Self.exists(precious), "a file in an ordinary folder is never removed")
        let lookalike = directory.appending(path: "IterSend-not-a-uuid", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: lookalike, withIntermediateDirectories: true)
        let inside = lookalike.appending(path: "x.iter")
        try Data("x".utf8).write(to: inside)
        #expect(!SendFile.remove(inside) && Self.exists(inside), "the name must be IterSend- and a UUID")
    }

    @Test func removingTwiceIsHarmless() throws {
        let sent = try SendFile.write(Self.file(), in: try Self.scratch())
        #expect(SendFile.remove(sent))
        #expect(!SendFile.remove(sent), "the share's end can be reported twice (shared, then failed): the second removes nothing and does not throw")
    }

    // MARK: Swept at launch

    @Test func aLeftoverFromTwoHoursAgoIsSweptAndTenMinutesAndNowAreKept() throws {
        let directory = try Self.scratch()
        let now = Date()
        let old = try Self.leftover(in: directory, age: 2 * 3600, now: now)
        let recent = try Self.leftover(in: directory, age: 10 * 60, now: now)
        let mine = try SendFile.write(Self.file(), in: directory).deletingLastPathComponent()   // made by this process, just now
        let removed = SendFile.sweepLeftovers(in: directory, launchedAt: now)
        #expect(removed == [old.lastPathComponent])
        #expect(!Self.exists(old))
        #expect(Self.exists(recent), "ten minutes old: possibly another process's share in progress")
        #expect(Self.exists(mine), "made by this process: never swept")
    }

    @Test func theSweepTouchesOnlySendFolders() throws {
        let directory = try Self.scratch()
        let now = Date()
        let old = Date(timeIntervalSinceNow: -5 * 3600)
        for name in ["Documents", "IterSend-not-a-uuid", "IterSend-\(UUID().uuidString).iter"] {
            let url = directory.appending(path: name, directoryHint: name.hasSuffix(".iter") ? .notDirectory : .isDirectory)
            if name.hasSuffix(".iter") { try Data("file".utf8).write(to: url) } else { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
            try FileManager.default.setAttributes([.creationDate: old], ofItemAtPath: url.path)
        }
        #expect(SendFile.sweepLeftovers(in: directory, launchedAt: now).isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path).count == 3)
    }

    @Test func aMissingFolderSweepsNothing() {
        let missing = FileManager.default.temporaryDirectory.appending(path: "iter-sendfile-missing-\(UUID().uuidString)")
        #expect(SendFile.sweepLeftovers(in: missing).isEmpty)
    }

    @Test func theLibraryAndATripAreWrittenWhereTheCallerSays() throws {
        let directory = try Self.scratch()
        let model = try AppContainer.test(seed: true).libraryModel()
        let library = try SendFile.library(model, in: directory)
        #expect(library.deletingLastPathComponent().deletingLastPathComponent().standardizedFileURL == directory.standardizedFileURL)
        let id = try #require(model.trips.first?.id)
        let trip = try #require(try SendFile.trip(id, from: model, in: directory))
        #expect(trip.deletingLastPathComponent().deletingLastPathComponent().standardizedFileURL == directory.standardizedFileURL)
        #expect(SendFile.remove(library) && SendFile.remove(trip))
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path).isEmpty)
    }

    @Test func theAgeIsOneHour() {
        #expect(SendFile.leftoverAge == 3600)
    }

    // MARK: Which launches sweep

    @Test func onlyTheOwnersLiveOnDiskLaunchSweeps() async throws {
        let directory = try Self.scratch()
        let now = Date()
        let old = try Self.leftover(in: directory, age: 2 * 3600, now: now)
        let render = "com.dwjames.iter.render"
        let real = try Self.scratch().appending(path: "Real/Iter.store")   // never opened: only where the real folder would be
        let storeA = try Self.scratch().appending(path: "Library/Iter.store"), storeB = try Self.scratch().appending(path: "Library/Iter.store")
        let onDisk = try AppContainer.live(options: LaunchOptions(storePath: storeA.path), bundleID: render, environment: [:], realStoreURL: real)
        let inMemory = try AppContainer.live(options: LaunchOptions(inMemoryStore: true), bundleID: render, environment: [:], realStoreURL: real)
        let sample = try AppContainer.live(options: LaunchOptions(storePath: storeB.path, sampleData: true), bundleID: render, environment: [:],
                                           realStoreURL: real)
        let owner = StorePlacement.realBundleID

        #expect(SendFile.sweepAtLaunch(for: inMemory, bundleID: owner, environment: [:], in: directory, launchedAt: now).isEmpty, "-IterInMemoryStore")
        #expect(SendFile.sweepAtLaunch(for: sample, bundleID: owner, environment: [:], in: directory, launchedAt: now).isEmpty, "sample data")
        #expect(SendFile.sweepAtLaunch(for: onDisk, bundleID: render, environment: [:], in: directory, launchedAt: now).isEmpty, "the render copy")
        #expect(SendFile.sweepAtLaunch(for: onDisk, bundleID: owner, environment: ["XCTestConfigurationFilePath": "/x"], in: directory, launchedAt: now).isEmpty, "a test host")
        #expect(Self.exists(old), "none of those swept it")
        #expect(SendFile.sweepAtLaunch(for: onDisk, bundleID: owner, environment: [:], in: directory, launchedAt: now) == [old.lastPathComponent],
                "the owner's process on an on-disk container sweeps")
        #expect(!Self.exists(old))
    }
}

@Suite("Library file notice") struct LibraryFileNoticeTests {
    @Test func theWordsAreDesignsOwn() {
        #expect(LibraryFileNotice.text == "Includes booking links, confirmation numbers and stay notes.")
    }
}
