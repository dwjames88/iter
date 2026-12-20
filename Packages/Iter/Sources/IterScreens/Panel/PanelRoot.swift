import SwiftUI
import IterFeatures
import IterModel
import IterUI

/// The panel's content (DESIGN 1): the screen for `AppNavigator`'s root and top level, with the bar or search row that screen has. It adds
/// no surface of its own (the shell's sheet, sidebar or inspector supplies it), takes the width and height it is given, and moves only by
/// asking the navigator. It holds no `NavigationStack`: the shell wraps it in one bound to `AppNavigator.path` when it wants the system's
/// push, and hides this view's search row and bars (`showsSearchRow`, `showsBars`) when the system draws its own.
///
/// `init(models:level:...)` draws one level of the stack and no other, whatever the navigator's top is: the shell's stack draws each of
/// its pages that way, so a page under a push keeps showing what it showed.
public struct PanelRoot: View {
    let models: PanelModels
    var presentation: PanelPresentation
    var showsSearchRow: Bool
    var showsBars: Bool
    /// The level this view is for: nil follows the navigator's top; `.some(route)` is that level and `.some(nil)` the root page.
    var pinned: PanelRoute??

    @Environment(\.locale) private var locale

    public init(models: PanelModels, presentation: PanelPresentation = .platform, showsSearchRow: Bool = true, showsBars: Bool = true) {
        self.models = models
        self.presentation = presentation
        self.showsSearchRow = showsSearchRow
        self.showsBars = showsBars
    }

    /// One level addressed by its route; nil is the root page (Home, or the Go tray when Go is the root).
    public init(models: PanelModels, level: PanelRoute?, presentation: PanelPresentation = .platform, showsSearchRow: Bool = true,
                showsBars: Bool = true) {
        self.init(models: models, presentation: presentation, showsSearchRow: showsSearchRow, showsBars: showsBars)
        pinned = .some(level)
    }

    /// The screen this view draws.
    var screen: PanelScreen { PanelScreen(root: navigator.root, top: pinned ?? navigator.top) }

    private var navigator: AppNavigator { models.navigator }
    private var find: FindModel { models.find }
    private var detent: PanelDetent { navigator.detent }

    public var body: some View {
        VStack(spacing: 0) {
            level
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.panelPresentation, presentation)
        .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: navigator.path)
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // MARK: Levels

    @ViewBuilder private var level: some View {
        switch screen {
        case .home: home
        case .goTray: GoTrayView(models: models, detent: detent)
        case .homeOverGo, .seeAll: bar { home }
        case .suggestions:
            searchRow(.cancel)
            SuggestionsView(models: models, detent: detent)
        case .results:
            searchRow(.more)
            ResultsView(models: models, detent: detent)
        case .place(let id):
            bar(title: detent == .small ? find.card?.name : nil, trailing: { share; close }) {
                PlaceCardView(models: models, detent: detent).onAppear { models.openPlace(id) }
            }
        case .stop:
            bar(title: detent == .small ? find.card?.name : nil, trailing: { share; close }) {
                PlaceCardView(models: models, detent: detent, isStop: true)
            }
        case .trip(let id):
            bar(trailing: { share; tripMenu }) { TripView(models: models, tripID: id, detent: detent) }
        }
    }

    private var home: some View {
        VStack(spacing: 0) {
            searchRow(.more)
            HomeView(models: models, detent: detent)
        }
    }

    // MARK: Search row

    @ViewBuilder private func searchRow(_ trailing: PanelSearchRow.Trailing) -> some View {
        if showsSearchRow {
            PanelSearchRow(find: find, trailing: trailing,
                           onFocus: { navigator.beginSearch() },
                           onSubmit: { find.submit(); navigator.showResults() },
                           onClear: { if navigator.top == .results { find.clear(); navigator.clearSearch() } else { find.text = "" } },
                           onCancel: { find.clear(); navigator.clearSearch() })
        }
    }

    // MARK: Bar

    private func bar<Content: View, Trailing: View>(title: String? = nil, @ViewBuilder trailing: () -> Trailing, @ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0) {
            if showsBars { PanelBar(showsBack: navigator.canGoBack, title: title, onBack: { navigator.back() }, trailing: trailing) }
            content()
        }
    }

    private func bar<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        bar(trailing: { EmptyView() }, content: content)
    }

    private var share: some View {
        PanelCircleButton(systemImage: "square.and.arrow.up", label: String(localized: "Share", locale: locale, comment: "VoiceOver: share the open place or trip"))
    }

    private var close: some View {
        PanelCircleButton(systemImage: "xmark", label: String(localized: "Close", locale: locale, comment: "VoiceOver: close the place card")) {
            find.deselect()
            navigator.back()
        }
    }

    private var tripMenu: some View {
        PanelCircleMenu(systemImage: "ellipsis", label: String(localized: "More", locale: locale, comment: "VoiceOver: the trip's More menu")) {
            Button(String(localized: "Rename", locale: locale), systemImage: "pencil") {}
            Button(String(localized: "Change Dates…", locale: locale), systemImage: "calendar") {}
            Button(String(localized: "Set Start Place…", locale: locale), systemImage: "mappin.and.ellipse") {}
            Button(String(localized: "Duplicate", locale: locale), systemImage: "plus.square.on.square") {}
            Button(String(localized: "Move to Folder", locale: locale), systemImage: "folder") {}
            Button(String(localized: "Delete", locale: locale), systemImage: "trash", role: .destructive) {}
        }
    }
}

/// Which screen the panel shows: the root's own when nothing is pushed, else the top level's. A value so the choice can be read without
/// drawing (`PanelRoot` switches over it; the navigation tests assert it).
public enum PanelScreen: Equatable, Sendable {
    case home, goTray, homeOverGo, suggestions, results, seeAll
    case place(UUID)
    case stop(trip: UUID, stop: UUID)
    case trip(UUID)

    public init(root: IterFeatures.PanelRoot, top: PanelRoute?) {
        switch top {
        case nil: self = root == .go ? .goTray : .home
        case .home?: self = .homeOverGo
        case .suggestions?: self = .suggestions
        case .results?: self = .results
        case .place(let id)?: self = .place(id)
        case .stop(let trip, let stop)?: self = .stop(trip: trip, stop: stop)
        case .trip(let id)?: self = .trip(id)
        case .allTrips?, .savedPlaces?: self = .seeAll
        }
    }
}
