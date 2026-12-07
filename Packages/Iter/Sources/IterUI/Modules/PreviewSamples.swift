import IterModel
import SwiftUI

/// Sample data for the previews of the kit: Mon 7 Dec 2026, 6:20 PM in Moab, and the numbers of the wireframes
/// (`docs/redesign/wireframes/SAMPLE-DATA.md`). Not used by shipping code.
enum PreviewSamples {
    static let denver = TimeZone(identifier: "America/Denver")!
    static let today = LocalDay(year: 2026, month: 12, day: 7)

    static func at(_ day: Int, _ h: Int, _ m: Int, _ s: Int = 0) -> Date {
        LocalDay(year: 2026, month: 12, day: day).at(hour: h, minute: m, in: denver).addingTimeInterval(Double(s))
    }

    static let mesaChip = PlaceRowView.Chip(kind: .goldenMorning, time: at(8, 7, 24), zone: denver, score: 58, band: .good, confidence: .high, caption: ChipCaption(dayWord: "tomorrow"))

    static func lightDay(_ d: Int = 8) -> LightBar.Day {
        let start = LocalDay(year: 2026, month: 12, day: d).start(in: denver)
        return LightBar.Day(start: start, end: start.addingTimeInterval(86_400), zone: denver, civilDawn: at(d, 6, 54), sunrise: at(d, 7, 24),
                            goldenMorningEnd: at(d, 8, 5), goldenEveningStart: at(d, 16, 17), sunset: at(d, 16, 58), civilDusk: at(d, 17, 28))
    }
}

private struct ModulePreview: View {
    @State private var selection: WeekGrid.Selection? = WeekGrid.Selection(column: 0, kind: .goldenMorning)
    @State private var day: Int? = 2

    private static let columns = ["Tue 8", "Wed 9", "Thu 10", "Fri 11", "Sat 12", "Sun 13", "Mon 14"].enumerated().map {
        WeekGrid.Column(id: $0.offset, weekday: String($0.element.prefix(3)), date: String($0.element.dropFirst(4)), longWeekday: String($0.element.prefix(3)))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ActionTileRow {
                    ActionTile("Add to Trip", systemImage: "plus", emphasis: .prominent)
                    ActionTile("Saved", systemImage: "bookmark", isDone: true, doneSystemImage: "bookmark.fill")
                    ActionTile("Directions", systemImage: "location.fill")
                    ActionTileMenu("More", systemImage: "ellipsis") { Button("Share") {} }
                }
                FactPairs([.init("Dates", "Dec 8 – 11"), .init("Stops", "9"), .init("Driving", "9 h 55 min"), .init("Distance", "433 mi")])
                DayStrip([.init(id: 0, title: "Tue 8", subtitle: "2 stops", bestScore: 68), .init(id: 1, title: "Wed 9", subtitle: "3 stops", bestScore: 79),
                          .init(id: 2, title: "Thu 10", subtitle: "2 stops", bestScore: 82), .init(id: 3, title: "Fri 11", subtitle: "2 stops", bestScore: nil, hasConflict: true)],
                         selection: $day)
                WeekGridModule(title: "Light This Week", legend: "Dashed outline: low confidence", columns: Self.columns,
                               rows: [.init(kind: .goldenMorning, cells: [58, 81, 82, 75, 27, 82, 83].map { WeekGrid.Cell(score: $0) }),
                                      .init(kind: .goldenEvening, cells: [36, 78, 75, 74, 43, 71, 81].map { WeekGrid.Cell(score: $0, isLowConfidence: $0 < 50) })],
                               selection: $selection)
                ModuleCard(title: "Sky at Sunrise") { CloudBars(high: 0.44, mid: 0, low: 0.49) }
            }
            .padding()
        }
    }
}

#Preview("Modules, light") { ModulePreview().preferredColorScheme(.light) }
#Preview("Modules, dark") { ModulePreview().preferredColorScheme(.dark) }
