import Foundation

/// The sentences of the import flow, shared by the Mac and iPhone apps.
public enum ImportText {
    /// Said after the summary when some of the file's costs could not be read; the second sentence only when a trip or stop that was
    /// already here kept its own.
    public static let costsNotRead = "Costs in this file could not be read."
    public static let yoursWereKept = "Yours were kept."

    public static func summary(_ s: ImportSummary, fileName: String) -> String {
        let kept = s.tripsThatKeptTheirCosts + s.stopsThatKeptTheirCosts > 0 ? " " + yoursWereKept : ""
        let costs = s.tripsWithUnreadableCosts + s.stopsWithUnreadableCosts > 0 ? " " + costsNotRead + kept : ""
        if s.isEmpty { return "\"\(fileName)\" is already in your library. Nothing changed." + costs }
        var parts: [String] = []
        if s.tripsAdded > 0 { parts.append("added \(count(s.tripsAdded, "trip"))") }
        if s.tripsUpdated > 0 { parts.append("updated \(count(s.tripsUpdated, "trip"))") }
        if s.tripsRemoved > 0 { parts.append("removed \(count(s.tripsRemoved, "trip")) that were deleted elsewhere") }
        if s.placesAdded > 0 { parts.append("added \(count(s.placesAdded, "place"))") }
        if s.foldersAdded > 0 { parts.append("added \(count(s.foldersAdded, "folder"))") }
        var text = parts.joined(separator: ", ")
        text = text.prefix(1).uppercased() + text.dropFirst() + "."
        if s.asCopy { text += " Everything came in as new copies." }
        return text + costs
    }

    public static func reason(for error: any Error) -> String {
        "That file isn't an Iter trip Iter can read. (\(error.localizedDescription))"
    }

    private static func count(_ n: Int, _ noun: String) -> String { n == 1 ? "1 \(noun)" : "\(n) \(noun)s" }
}
