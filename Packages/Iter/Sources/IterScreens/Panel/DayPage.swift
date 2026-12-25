import SwiftUI
import IterCosts
import IterFeatures
import IterModel
import IterPlan
import IterSky
import IterUI

/// A day's page in the Mac's content column (DESIGN 1.4, 2.5; REVIEW-12 section C): the Day pane (the day's title, route, its figures and flags), the day's light bar on a day with a Photo stop,
/// and the day as a timeline with Add Stop at its end. It is what the trip's page drew below its header, costs bar and day strip, and nothing else: the trip's own page is the overview, the
/// days are chosen in the sidebar, and a stop is pushed over this page in the column's stack. The rows are `DayTimelineView`, the trip-editing worker's, as they are.
public struct DayPage: View {
    let models: PanelModels
    let tripID: UUID

    @Environment(\.locale) private var locale
    @State private var openLeave: String?

    public init(models: PanelModels, tripID: UUID) {
        self.models = models
        self.tripID = tripID
    }

    private var model: BuildModel { models.buildModel(for: tripID) }
    /// The trip's cost model; nil with no costs store (a live container), which draws nothing of cost.
    private var costs: TripCostsModel? { models.costsModel(for: tripID) }
    private var today: LocalDay { models.library.today }

    public var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                PanelStateNotes(models: models, showsSample: false)
                if let header = model.header { content(header) } else { notFound }
            }
            .padding(.horizontal, PanelMetrics.margin)
            .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .onAppear { models.showsCosts(for: tripID) }
        .onDisappear { models.hidesCosts(for: tripID) }
    }

    @ViewBuilder private func content(_ header: BuildHeader) -> some View {
        let day = model.selectedDay ?? 0
        if model.stops.isEmpty {
            ContentUnavailableView {
                Label(String(localized: "No stops yet", locale: locale), systemImage: "point.bottomleft.forward.to.point.topright.scurvepath")
            } description: {
                Text("Add a saved place, or search and choose Add to Trip.")
            } actions: {
                AddStopHost(models: models, tripID: tripID, day: day) { open in Button("Add Stop", action: open).buttonStyle(.bordered) }
            }
        } else {
            let items = TripTimeline.items(day: day, rows: model.rows, locale: locale, unit: header.distanceUnit, today: today)
            if let d = dayHeader { dayBlock(d) }
            DayTimelineView(models: models, tripID: tripID, day: day, items: items, openLeave: $openLeave, fuelAt: { fuelValue(forDriveAt: $0) },
                            onAddPrice: { models.navigator.addPrice(trip: tripID) })
        }
    }

    private var notFound: some View {
        ContentUnavailableView {
            Label(String(localized: "Trip not found", locale: locale), systemImage: "point.bottomleft.forward.to.point.topright.scurvepath")
        } description: {
            Text("This trip is no longer in your library.")
        }
    }

    /// The selected day's header from the plan.
    var dayHeader: BuildDayHeader? {
        model.rows.lazy.compactMap { row -> BuildDayHeader? in
            if row.day == model.selectedDay, case .dayHeader(let h) = row.kind { h } else { nil }
        }.first
    }

    /// The cost model's fuel lines for the drive at `index`, when it has a fuel line to draw (none with no vehicle, none while the drive loads).
    private func fuelValue(forDriveAt index: Int) -> DriveFuelValue? {
        guard let costs, costs.driveFuel.indices.contains(index) else { return nil }
        let value = costs.driveFuel[index]
        return value.fuelLine == nil ? nil : value
    }

    // MARK: The day

    /// The Day pane (with its cost half where the trip has a cost model, the schedule's half alone where it has none), then, on a day with a Photo stop, the light bar with the day's Moon.
    @ViewBuilder private func dayBlock(_ d: BuildDayHeader) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let pane = TripView.dayPane(day: d.index, build: model, costs: costs, deviceZone: models.deviceZone, today: today, locale: locale) {
                pane.environment(\.iterProbePrefix, "day.").iterProbe("trip.dayPane")
            }
            if TripTimeline.hasPhotoStop(day: d.index, rows: model.rows) {
                lightBar(d)
                if let moon = TripView.moonCaption(d, hasPhotoStop: true, locale: locale) {
                    Text(moon).font(IterFont.caption).foregroundStyle(IterText.secondary).iterProbe("day.moonCaption")
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
        }
    }

    /// The day's light, with its labels from the stops whose windows the bar outlines (the first light stop's sunrise, the last's sunset).
    private func lightBar(_ d: BuildDayHeader) -> some View {
        let zone = d.timeZone, m = d.light.morning, e = d.light.evening
        let windows = model.stops.filter { $0.windowStart != nil && stopDay($0) == d.index }.compactMap { s in
            s.windowStart.flatMap { start in s.windowEnd.map { TimeSpan(start: start, end: $0) } }
        }
        let day = LightBar.Day(start: d.date.start(in: zone), end: d.date.adding(days: 1).start(in: zone), zone: zone, civilDawn: m?.civilDawn, sunrise: m?.sunrise,
                               goldenMorningEnd: m?.sixDegreesUp, goldenEveningStart: e?.sixDegreesDown, sunset: e?.sunset, civilDusk: e?.civilDusk)
        return LightBar(day: day, windows: windows, now: d.date == LocalDay(models.now, in: zone) ? models.now : nil,
                        labels: .sun(sunrise: m?.sunrise, sunset: e?.sunset), summary: lightSummary(d, m, e))
            .iterProbe("day.lightBar")
    }

    private func stopDay(_ s: BuildStop) -> Int? {
        model.rows.first { if case .stop(let x) = $0.kind { x.id == s.id } else { false } }?.day
    }

    /// "Light on Thursday, December 10. Sunrise 7:25 AM at Mesa Arch. Sunset 4:56 PM at Delicate Arch."
    private func lightSummary(_ d: BuildDayHeader, _ m: DayLightSpans.Morning?, _ e: DayLightSpans.Evening?) -> String {
        func name(_ id: UUID?) -> String { model.stops.first { $0.id == id }?.name ?? "" }
        var parts = [String(localized: "Light on \(TimeText.longDay(d.date, locale: locale)).", locale: locale)]
        if let rise = m?.sunrise { parts.append(String(localized: "Sunrise \(TimeText.time(rise, in: d.timeZone, locale: locale)) at \(name(m?.stopID)).", locale: locale)) }
        if let set = e?.sunset { parts.append(String(localized: "Sunset \(TimeText.time(set, in: d.timeZone, locale: locale)) at \(name(e?.stopID)).", locale: locale)) }
        return parts.joined(separator: " ")
    }
}
