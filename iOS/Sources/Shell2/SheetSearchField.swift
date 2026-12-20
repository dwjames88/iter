import SwiftUI
import UIKit
import IterFeatures
import IterScreens
import IterUI

/// The search field of the iPhone sheet, in the two routes of DESIGN.md overrule 5, chosen by `-IterSearchField system|hosted` (the
/// system's `.searchable` in the navigation bar, or a hosted `UISearchBar` above the panel). A trial: one of the two is deleted when
/// phase 1 closes. Both do what the panel's own search row does, through the same four actions. It goes on the stack's root page only,
/// so a pushed card has no field; `isShown` is false for a root that has none (the Go tray). The iPad's sidebar uses it too.
struct SheetSearchField: ViewModifier {
    let models: PanelModels
    let isShown: Bool
    private var route: LaunchOptions.SearchFieldChoice { models.container.options.searchField ?? .system }

    @Bindable private var find: FindModel
    @State private var isPresented = false
    @State private var detentBeforeSearch: PanelDetent?
    @FocusState private var focused: Bool

    init(models: PanelModels, isShown: Bool) {
        self.models = models
        self.isShown = isShown
        find = models.find
    }

    private var navigator: AppNavigator { models.navigator }
    private static let prompt = "Places, spots or a request"
    /// A root page with no bar starts below the sheet's grabber.
    static let grabberHeight: CGFloat = 12
    private static var grabberClearance: some View { Color.clear.frame(height: grabberHeight) }

    // MARK: What the field does (the panel's search row: focus, Return, clear, Cancel)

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
        switch route {
        case .system:
            content
                .toolbar(isShown ? .automatic : .hidden, for: .navigationBar)
                .navigationBarTitleDisplayMode(.inline)
                .searchable(text: $find.text, isPresented: $isPresented, placement: .toolbarPrincipal, prompt: Self.prompt)
                .searchFocused($focused)
                .onSubmit(of: .search) { submit() }
                .onChange(of: focused) { _, isFocused in if isFocused { focus() } }
                .onChange(of: isPresented) { _, isOn in if !isOn, navigator.top == .suggestions || navigator.top == .results { cancel() } }
                .onChange(of: find.text) { _, text in if text.isEmpty, navigator.top == .results { clear() } }
                .onChange(of: navigator.searchFocusRequest) { focused = true }   // the iPad's Search button and ⌘F
                .toolbar {
                    if isShown {
                        ToolbarItem(placement: .topBarTrailing) { Menu { PanelMoreMenuItems() } label: { Label("More", systemImage: "ellipsis") } }
                    }
                }
                .safeAreaInset(edge: .top, spacing: 0) { if !isShown { Self.grabberClearance } }
                .task { if navigator.isSearching { isPresented = true; focused = true } }
        case .hosted:
            content
                .toolbar(.hidden, for: .navigationBar)
                .safeAreaInset(edge: .top, spacing: 0) {
                    if !isShown {
                        Self.grabberClearance
                    } else {
                        HStack(spacing: 8) {
                            HostedSearchBar(text: $find.text, prompt: Self.prompt, isSearching: navigator.isSearching,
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
}

/// A `UISearchBar` as the sheet's field: minimal style, its own Cancel while a search is being typed, text in step with the Find model.
struct HostedSearchBar: UIViewRepresentable {
    @Binding var text: String
    var prompt: String
    var isSearching: Bool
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
        if isSearching { DispatchQueue.main.async { bar.becomeFirstResponder() } }
        return bar
    }

    func updateUIView(_ bar: UISearchBar, context: Context) {
        context.coordinator.parent = self
        if bar.text != text { bar.text = text }
        if bar.showsCancelButton != isSearching { bar.setShowsCancelButton(isSearching, animated: true) }
    }

    final class Coordinator: NSObject, UISearchBarDelegate {
        var parent: HostedSearchBar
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
