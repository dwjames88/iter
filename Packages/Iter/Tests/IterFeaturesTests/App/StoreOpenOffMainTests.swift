import Foundation
import Testing
import IterModel
import IterStore
@testable import IterFeatures

/// The launch gate's package half (R19-12): the store opens off the main thread, the main actor stays free while it does, a held opener
/// is released by the test and by nothing else, and every error the opener throws comes out as it did when the open was synchronous.
/// Scratch folders under the temporary directory and in-memory containers only: the real store's path is never named.
@MainActor
@Suite("Store open off the main thread", .timeLimit(.minutes(2))) struct StoreOpenOffMainTests {
    static let render = "com.dwjames.iter.render"

    /// A one-shot gate. `block()` parks the calling thread until `open()` (the opener runs on a background thread, where parking is fine);
    /// `wait()` suspends the caller without parking a thread. No clock anywhere: only the test opens it.
    final class Latch: @unchecked Sendable {
        private let condition = NSCondition()
        private var isOpen = false
        private var waiters: [CheckedContinuation<Void, Never>] = []

        func open() {
            condition.lock()
            isOpen = true
            let pending = waiters
            waiters = []
            condition.broadcast()
            condition.unlock()
            for waiter in pending { waiter.resume() }
        }

        func block() {
            condition.lock()
            while !isOpen { condition.wait() }
            condition.unlock()
        }

        func wait() async {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                condition.lock()
                if isOpen { condition.unlock(); continuation.resume() } else { waiters.append(continuation); condition.unlock() }
            }
        }
    }

    struct Boom: Error, Equatable {}

    @MainActor final class Flag { var value = false }

    /// Which thread each open ran on, written by the opener's thread and read by the test.
    final class Threads: @unchecked Sendable {
        private let lock = NSLock()
        private var onMain: [Bool] = []
        func note(_ value: Bool) { lock.lock(); onMain.append(value); lock.unlock() }
        var all: [Bool] { lock.lock(); defer { lock.unlock() }; return onMain }
    }

    /// A container factory that notes which thread the opener ran on, signals `entered`, and (off the main thread only: a blocked main
    /// thread would freeze the test, which is the failure it reports) parks until `hold` opens.
    static func factory(entered: Latch? = nil, hold: Latch? = nil, threads: Threads) -> StoreContainerFactory {
        StoreContainerFactory(openCurrent: { _ in
            let onMain = Thread.isMainThread
            threads.note(onMain)
            entered?.open()
            if !onMain { hold?.block() }
            return try IterStoreSchema.makeInMemoryContainer()
        }, openLegacyV4: { _ in throw Boom() })
    }

    static func scratch() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "iter-open-offmain-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// A file placement inside `folder` (never the real store's folder, which is `folder/Real`).
    static func options(in folder: URL, seed: Bool = false) -> (LaunchOptions, store: URL, real: URL) {
        let store = folder.appending(path: "Library/Iter.store")
        let real = folder.appending(path: "Real/Iter.store")
        return (LaunchOptions(storePath: store.path, sampleData: true, seedTrip: seed), store, real)
    }

    static func open(_ options: LaunchOptions, real: URL, containers: StoreContainerFactory) async throws -> AppContainer {
        try await AppContainer.openComposed(options: options, bundleID: render, environment: [:], realStoreURL: real, appVersion: nil,
                                            now: nil, preferences: nil, containers: containers, warmOutlines: {})
    }

    @Test func theStoreOpensOnABackgroundThread() async throws {
        let folder = try Self.scratch()
        let (options, store, real) = Self.options(in: folder)
        let threads = Threads()
        let container = try await Self.open(options, real: real, containers: Self.factory(threads: threads))
        #expect(threads.all == [false], "the opener ran once, and not on the main thread")
        #expect(container.store.placement == .file(store.standardizedFileURL.resolvingSymlinksInPath()))
    }

    @Test func theMainActorIsFreeWhileTheOpenerHolds() async throws {
        let folder = try Self.scratch()
        let (options, _, real) = Self.options(in: folder)
        let threads = Threads()
        let entered = Latch(), hold = Latch()
        let finished = Flag()
        let task = Task { () throws -> AppContainer in
            defer { finished.value = true }
            return try await Self.open(options, real: real, containers: Self.factory(entered: entered, hold: hold, threads: threads))
        }
        await entered.wait()
        // The opener is inside the container factory and parked. This line runs on the main actor, so the open does not hold it.
        for _ in 0..<200 { await Task.yield() }
        #expect(!finished.value, "the open is still held: nothing released it")
        #expect(threads.all == [false], "and it is held on a background thread")
        hold.open()
        let container = try await task.value
        #expect(finished.value)
        #expect(container.library.trips.all().isEmpty)
    }

    @Test func aContainerOpenedOffTheMainThreadIsUsableOnIt() async throws {
        // The container was made on another thread; the library, its main context, a save and a second open on the same file are made here.
        let folder = try Self.scratch()
        let (options, store, real) = Self.options(in: folder, seed: true)
        let seeded: Int
        do {
            let first = try await Self.open(options, real: real, containers: .live)
            seeded = first.library.trips.all().count
            #expect(seeded >= 1, "the sample library was seeded through the main context")
            _ = first.library.trips.create(name: "After the open", startDay: LocalDay(iso: "2027-03-10")!, dayCount: 2)
            first.library.flush()
            #expect(first.library.lastSaveError == nil)
            #expect(FileManager.default.fileExists(atPath: store.path))
        }
        let again = try await Self.open(Self.options(in: folder).0, real: real, containers: .live)
        #expect(again.library.trips.all().count == seeded + 1, "the save reached the file the second open read")
        #expect(again.library.trips.all().contains { $0.name == "After the open" })
    }

    @Test func aStorePathInsideTheRealFolderIsStillRefused() async throws {
        let folder = try Self.scratch()
        let real = folder.appending(path: "Real/Iter.store")
        let options = LaunchOptions(storePath: folder.appending(path: "Real/Other.store").path)
        let threads = Threads()
        await #expect(throws: AppContainerError.self) {
            _ = try await Self.open(options, real: real, containers: Self.factory(threads: threads))
        }
        #expect(threads.all.isEmpty, "refused before anything opened")
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: "Real").path))
    }

    @Test func anOpenerThatThrowsComesOutAsTheSameStoreOpenFailed() async throws {
        let folder = try Self.scratch()
        let (options, _, real) = Self.options(in: folder)
        let failing = StoreContainerFactory(openCurrent: { _ in throw Boom() }, openLegacyV4: { _ in throw Boom() })
        do {
            _ = try await Self.open(options, real: real, containers: failing)
            Issue.record("the open should have thrown")
        } catch AppContainerError.storeOpenFailed(let underneath) {
            guard case StoreOpenError.openFailed(let cause) = underneath else { Issue.record("expected openFailed, got \(underneath)"); return }
            #expect(cause is Boom)
        } catch {
            Issue.record("expected storeOpenFailed, got \(error)")
        }
    }

    @Test func aStoreThatCannotBeReadFailsAndNothingInItChanges() async throws {
        // Not a store: the schema read fails (or finds none it knows). The failure leaves the file's bytes and the folder as they were.
        let folder = try Self.scratch()
        let (options, store, real) = Self.options(in: folder)
        try FileManager.default.createDirectory(at: store.deletingLastPathComponent(), withIntermediateDirectories: true)
        let bytes = Data("this is not a SwiftData store".utf8)
        try bytes.write(to: store)
        let before = try FileManager.default.contentsOfDirectory(atPath: store.deletingLastPathComponent().path).sorted()
        let threads = Threads()
        do {
            _ = try await Self.open(options, real: real, containers: Self.factory(threads: threads))
            Issue.record("the open should have thrown")
        } catch AppContainerError.storeOpenFailed(let underneath) {
            switch underneath as? StoreOpenError {
            case .schemaDetectionFailed?, .unrecognizedSchema?: break
            default: Issue.record("expected the schema read to fail, got \(underneath)")
            }
        } catch {
            Issue.record("expected storeOpenFailed, got \(error)")
        }
        #expect(try Data(contentsOf: store) == bytes)
        #expect(try FileManager.default.contentsOfDirectory(atPath: store.deletingLastPathComponent().path).sorted() == before)
        #expect(threads.all.isEmpty, "no container was opened over it")
    }

    @Test func anInMemoryLaunchOpensTheSameWayAndTouchesNoDisk() async throws {
        let folder = try Self.scratch()
        let real = folder.appending(path: "Real/Iter.store")
        let container = try await Self.open(LaunchOptions(inMemoryStore: true), real: real, containers: .live)
        #expect(container.store.placement == .inMemory)
        #expect(container.store.activeURL == nil)
        #expect(!FileManager.default.fileExists(atPath: real.deletingLastPathComponent().path))
    }
}
