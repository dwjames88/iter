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

    init(models: PanelModels, isShown: Bool) {
        self.models = models
        self.isShown = isShown
        find = models.find
    }

    private var navigator: AppNavigator { models.navigator }
    /// A root page with no field starts below the sheet's grabber.
    static let grabberHeight: CGFloat = 12

    private func focus() {
        if !navigator.isSearching { detentBeforeSearch = navigator.detent }
        navigator.beginSearch()
    }
    private func submit() { find.submit(); navigator.showResults() }
    private func clear() { if navigator.top == .results { find.clear(); navigator.clearSearch() } else { find.text = "" } }
    private func cancel() {
        find.clear()
        navigator.clearSearch()
        if let detentBeforeSearch { navigator.detent = detentBeforeSearch }   // Cancel puts the sheet back where it was (overrule 5)
    }

    func body(content: Content) -> some View {
        content
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .top, spacing: 0) {
                if !isShown {
                    Color.clear.frame(height: Self.grabberHeight)
                } else {
                    HStack(spacing: 8) {
                        HostedSearchBar(text: $find.text, prompt: "Places, spots or a request", isSearching: navigator.isSearching,
                                        focusRequest: navigator.searchFocusRequest,
                                        onFocus: focus, onSubmit: submit, onClear: clear, onCancel: cancel)
                            .frame(maxWidth: .infinity)
                        if !navigator.isSearching {
                            Menu { PanelMoreMenuItems() } label: { Image(systemName: "ellipsis") }
                                .font(.body.weight(.semibold)).foregroundStyle(.primary).frame(width: 44, height: 44)
                                .background(ControlFill(), in: .circle).padding(.trailing, 16).accessibilityLabel("More")
                        }
                    }
                    .padding(.top, 10)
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
        if isSearching { DispatchQueue.main.async { bar.becomeFirstResponder() } }
        return bar
    }

    func updateUIView(_ bar: UISearchBar, context: Context) {
        context.coordinator.parent = self
        if bar.text != text { bar.text = text }
        if bar.showsCancelButton != isSearching { bar.setShowsCancelButton(isSearching, animated: true) }
        if context.coordinator.focusRequest != focusRequest {
            context.coordinator.focusRequest = focusRequest
            bar.becomeFirstResponder()
        }
    }

    final class Coordinator: NSObject, UISearchBarDelegate {
        var parent: HostedSearchBar
        var focusRequest = 0
        init(_ parent: HostedSearchBar) { self.parent = parent }

        func searchBarTextDidBeginEditing(_ bar: UISearchBar) { parent.onFocus() }

        func searchBar(_ bar: UISearchBar, textDidChange text: String) {
            parent.text = text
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
