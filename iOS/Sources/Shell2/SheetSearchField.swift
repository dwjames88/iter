import SwiftUI
import UIKit
import IterFeatures
import IterScreens
import IterUI

/// The search field of the panel's root page (DESIGN.md overrule 5): a hosted `UISearchBar` above the panel, with the More menu beside it,
/// doing what the panel's own search row does (focus, Return, clear, Cancel). It goes on the stack's root page only, so a pushed card has
/// none; `isShown` is false for a root that has none (the Go tray). The iPhone's sheet and the iPad's sidebar both use it.
struct SheetSearchField: ViewModifier {
    let models: PanelModels
    let isShown: Bool

    @Bindable private var find: FindModel
    @State private var detentBeforeSearch: PanelDetent?
    @Environment(\.locale) private var locale
    @Environment(\.morePresenter) private var more

    init(models: PanelModels, isShown: Bool) {
        self.models = models
        self.isShown = isShown
        find = models.find
    }

    private var navigator: AppNavigator { models.navigator }
    private func focus() {
        if !navigator.isSearching { detentBeforeSearch = navigator.detent }
        navigator.beginSearch()
    }
    private func submit() { navigator.submitSearch(find) }
    private func clear() { navigator.clearSearchField(find) }
    private func cancel() {
        navigator.clearSearch(find)
        if let detentBeforeSearch, navigator.detent != detentBeforeSearch { navigator.detent = detentBeforeSearch }   // Cancel puts the sheet back where it was (overrule 5)
    }

    func body(content: Content) -> some View {
        content
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .top, spacing: 0) {
                if !isShown {
                    Color.clear.frame(height: Shell2Layout.grabber)
                } else {
                    HStack(spacing: IterSpace.sm) {
                        HostedSearchBar(text: $find.text, prompt: PanelSearchPrompt.text(locale: locale), isSearching: navigator.isSearching,
                                        focusRequest: navigator.searchFocusRequest,
                                        onFocus: focus, onSubmit: submit, onClear: clear, onCancel: cancel)
                            .frame(maxWidth: .infinity)
                        // The menu is drawn when it has an item to open: each item is there because something opens (More menu sheets).
                        if !navigator.isSearching, let actions = more?.actions, !actions.isEmpty {
                            PanelCircleMenu(systemImage: "ellipsis", label: String(localized: "More", locale: locale, comment: "VoiceOver: the More menu beside the search field")) {
                                PanelMoreMenuItems(actions: actions)
                            }
                            .padding(.trailing, IterSpace.lg)
                        }
                    }
                    .padding(.top, Shell2Layout.fieldTop)
                }
            }
    }
}

/// A `UISearchBar`: minimal style, its own Cancel while a search is being typed, text in step with the Find model, and focus when the
/// navigator asks for it (the iPad's Search button, ⌘F).
struct HostedSearchBar: UIViewRepresentable {
    @Binding var text: String
    var prompt: String
    var isSearching: Bool
    var focusRequest: Int
    var onFocus: () -> Void
    var onSubmit: () -> Void
    var onClear: () -> Void
    var onCancel: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UISearchBar {
        let bar = UISearchBar()
        bar.searchBarStyle = .minimal
        bar.placeholder = prompt
        bar.autocapitalizationType = .none
        bar.autocorrectionType = .no
        bar.returnKeyType = .search
        bar.delegate = context.coordinator
        context.coordinator.focusRequest = focusRequest
        if isSearching { context.coordinator.focus(bar) }
        return bar
    }

    func updateUIView(_ bar: UISearchBar, context: Context) {
        context.coordinator.parent = self
        if bar.text != text { bar.text = text }
        if bar.showsCancelButton != isSearching { bar.setShowsCancelButton(isSearching, animated: true) }
        if context.coordinator.focusRequest != focusRequest {
            context.coordinator.focusRequest = focusRequest
            context.coordinator.focus(bar)
        }
    }

    final class Coordinator: NSObject, UISearchBarDelegate {
        var parent: HostedSearchBar
        var focusRequest = 0
        init(_ parent: HostedSearchBar) { self.parent = parent }

        /// Asks UIKit for focus after the view update that asked for it, never inside it: on iOS 26.5 `becomeFirstResponder()` called from
        /// `updateUIView` does not return (the update re-enters itself, "AttributeGraph: cycle detected" without end). The delegate then
        /// runs outside any update, and writes nothing when the navigator is already in the state it asks for.
        func focus(_ bar: UISearchBar) {
            DispatchQueue.main.async { bar.becomeFirstResponder() }
        }

        func searchBarTextDidBeginEditing(_ bar: UISearchBar) { parent.onFocus() }

        func searchBar(_ bar: UISearchBar, textDidChange text: String) {
            if parent.text != text { parent.text = text }
            if text.isEmpty { parent.onClear() }
        }

        func searchBarSearchButtonClicked(_ bar: UISearchBar) {
            bar.resignFirstResponder()
            parent.onSubmit()
        }

        func searchBarCancelButtonClicked(_ bar: UISearchBar) {
            bar.text = ""
            bar.resignFirstResponder()
            parent.onCancel()
        }
    }
}
