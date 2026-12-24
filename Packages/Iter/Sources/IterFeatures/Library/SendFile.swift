import Foundation

/// Writes an exported `.iter` v2 file to a temporary folder so the Mac can hand it to AirDrop ("Send to iPhone"). The
/// Mac's commands and the package tests both go through this, so the tests prove what the menu sends.
public enum SendFile {
    /// Writes `file` as `<temp>/<unique folder>/<suggested name>` (the file keeps its readable name for the receiver).
    public static func write(_ file: ExportedLibrary, in directory: URL = FileManager.default.temporaryDirectory) throws -> URL {
        let folder = directory.appending(path: "IterSend-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: file.suggestedFileName, directoryHint: .notDirectory)
        try file.data.write(to: url, options: .atomic)
        return url
    }

    // MARK: The folder is removed when the share ends

    /// The folders `write` makes are named `IterSend-<UUID>`.
    static let folderPrefix = "IterSend-"

    /// A leftover is swept at launch only when it was made more than this long before the launch. Another running process (a second build, a
    /// test host, the render copy) can share this temporary folder and be in the middle of a share, and a share takes minutes, never an hour.
    public static let leftoverAge: TimeInterval = 60 * 60

    /// Removes the folder `write` made for `url`: the one `IterSend-<UUID>` folder that holds it, and nothing else. Called when the share ends,
    /// whether it succeeded, failed or was cancelled. A URL that is not directly inside such a folder removes nothing.
    @discardableResult
    public static func remove(_ url: URL) -> Bool {
        let folder = url.deletingLastPathComponent()
        guard isSendFolder(folder) else { return false }
        return (try? FileManager.default.removeItem(at: folder)) != nil
    }

    static func isSendFolder(_ url: URL) -> Bool {
        let name = url.lastPathComponent
        return name.hasPrefix(folderPrefix) && UUID(uuidString: String(name.dropFirst(folderPrefix.count))) != nil
    }

    /// Removes `IterSend-<UUID>` folders in `directory` made more than `age` before `launchedAt`: what a crash or a kill left behind. A folder
    /// made by this process, or by another one that is mid-share, is newer than that and stays. Returns the names removed.
    @discardableResult
    public static func sweepLeftovers(in directory: URL = FileManager.default.temporaryDirectory, launchedAt: Date = Date(),
                                      olderThan age: TimeInterval = leftoverAge) -> [String] {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.creationDateKey, .isDirectoryKey]) else { return [] }
        var removed: [String] = []
        for item in items where isSendFolder(item) {
            guard let values = try? item.resourceValues(forKeys: [.creationDateKey, .isDirectoryKey]), values.isDirectory == true,
                  let created = values.creationDate, launchedAt.timeIntervalSince(created) > age else { continue }
            if (try? fm.removeItem(at: item)) != nil { removed.append(item.lastPathComponent) }
        }
        return removed.sorted()
    }

    /// The launch's sweep: only for the owner's own process on a live on-disk container. Never under `-IterInMemoryStore`, sample data, a test
    /// host or the render copy, whose temporary folder may hold the real app's share in progress.
    @MainActor
    @discardableResult
    public static func sweepAtLaunch(for container: AppContainer, bundleID: String?, environment: [String: String],
                                     in directory: URL = FileManager.default.temporaryDirectory, launchedAt: Date = Date()) -> [String] {
        guard container.dataMode == .live, case .file = container.store.placement,
              StorePlacement.isRealProcess(bundleID: bundleID, environment: environment) else { return [] }
        return sweepLeftovers(in: directory, launchedAt: launchedAt)
    }

    /// The one trip as a ready-to-send file, or nil when the trip is gone. The complete form: Send to iPhone moves a trip between his own devices.
    @MainActor
    public static func trip(_ id: UUID, from library: LibraryModel, in directory: URL = FileManager.default.temporaryDirectory) throws -> URL? {
        guard let file = try library.exportTrip(id, form: .complete) else { return nil }
        return try write(file, in: directory)
    }

    /// The whole library as a ready-to-send file.
    @MainActor
    public static func library(_ library: LibraryModel, in directory: URL = FileManager.default.temporaryDirectory) throws -> URL {
        try write(try library.exportLibrary(), in: directory)
    }
}
