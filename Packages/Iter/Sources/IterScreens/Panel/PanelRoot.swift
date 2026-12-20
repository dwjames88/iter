import SwiftUI
import IterFeatures
import IterModel
import IterUI

/// The panel's content (DESIGN 1): the screen for `AppNavigator`'s root and top level, with the bar or search row that screen has. It adds
/// no surface of its own (the shell's sheet, sidebar or inspector supplies it), takes the width and height it is given, and moves only by
/// asking the navigator. It holds no `NavigationStack`: the shell wraps it in one bound to `AppNavigator.path` when it wants the system's
/// push, and hides this view's search row and bars (`showsSearchRow`, `showsBars`) when the system draws its own.
public struct PanelRoot: View {
    let models: PanelModels
    var presentation: PanelPresentation
    var showsSearchRow: Bool
    var showsBars: Bool

    @Environment(\.locale) private var locale

    public init(models: PanelModels, presentation: PanelPresentation = .platform, showsSearchRow: Bool = true, showsBars: Bool = true) {
        self.models = models
        self.presentation = presentation
        self.showsSearchRow = showsSearchRow
        self.showsBars = showsBars
    }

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
        switch navigator.top {
        case nil:
            switch navigator.root {
            case .home: home
            case .go: GoTrayView(models: models, detent: detent)
            }
        case .home?, .allTrips?, .savedPlaces?: bar { home }
        case .suggestions?:
            searchRow(.cancel)
            SuggestionsView(models: models, detent: detent)
        case .results?:
            searchRow(.more)
            ResultsView(models: models, detent: detent)
        case .place(let id)?:
            bar(title: detent == .small ? find.card?.name : nil, trailing: { share; close }) {
                PlaceCardView(models: models, detent: detent).onAppear { models.openPlace(id) }
            }
        case .stop?:
            bar(title: detent == .small ? find.card?.name : nil, trailing: { share; close }) {
                PlaceCardView(models: models, detent: detent, isStop: true)
            }
        case .trip(let id)?:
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
