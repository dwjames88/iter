#if os(macOS)
import AppKit
import SwiftUI
import IterFeatures

/// Keyboard focus of the Mac window's sidebar search field, the way Apple's Maps handles it (DESIGN 1.4, 2.2). The field is the system's
/// (`.searchable`, placement `.sidebar`): AppKit keeps a field editor active until another view that accepts first responder takes it, and the map,
/// a card, the toolbar and every blank area do not, so the field could not be left. This coordinator, one per window:
///  - ends editing after a click anywhere outside the field (after the click completes, so a row that is clicked still receives it);
///  - Escape in the field: with text it clears the text, with none it ends editing and the search (`SearchEscapeAction`);
///  - gives focus back at launch if AppKit or SwiftUI gave it to the field and the user never asked for it;
///  - ⌘F (`focusField`) and a click in the field are the user's own focus.
/// The actions that touch the models are passed in, so the coordinator knows AppKit and nothing of the panel.
@MainActor
public final class SearchFocusCoordinator {
    public struct Actions {
        public var text: @MainActor () -> String
        public var clearText: @MainActor () -> Void
        public var endSearch: @MainActor () -> Void

        public init(text: @escaping @MainActor () -> String, clearText: @escaping @MainActor () -> Void, endSearch: @escaping @MainActor () -> Void) {
            self.text = text
            self.clearText = clearText
            self.endSearch = endSearch
        }
    }

    private weak var window: NSWindow?
    private let actions: Actions
    // Read only by deinit, which is not isolated; written only on the main actor.
    nonisolated(unsafe) private var monitors: [Any] = []
    nonisolated(unsafe) private var observers: [NSObjectProtocol] = []
    private var endsAfterClick = false

    /// The user put focus in the field (a click in it, ⌘F): launch's settling never takes it away.
    public private(set) var userFocusedSearch = false

    public init(window: NSWindow, actions: Actions) {
        self.window = window
        self.actions = actions
    }

    deinit {
        for monitor in monitors { NSEvent.removeMonitor(monitor) }
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
    }

    // MARK: The field

    /// The window's search field: the first `NSSearchField` anywhere in its view tree (the system puts the sidebar's in the sidebar or the toolbar).
    public var searchField: NSSearchField? {
        guard let root = window?.contentView?.superview ?? window?.contentView else { return nil }
        var queue: [NSView] = [root]
        while !queue.isEmpty {
            let view = queue.removeFirst()
            if let field = view as? NSSearchField { return field }
            queue.append(contentsOf: view.subviews)
        }
        return nil
    }

    /// The search field is the window's first responder, through its field editor.
    public var isEditing: Bool {
        guard let window, let field = searchField, let editor = field.currentEditor() else { return false }
        return window.firstResponder === editor
    }

    /// Ends editing: the window becomes its own first responder, so no caret and no focus ring are left in the field.
    public func endEditing() {
        guard isEditing, let window else { return }
        window.makeFirstResponder(nil)
    }

    /// ⌘F, the Search item and the Search button: the field takes focus and its text is selected. The user's own focus.
    public func focusField() {
        userFocusedSearch = true
        guard let window, let field = searchField else { return }
        window.makeFirstResponder(field)
        field.selectText(nil)
    }

    // MARK: Events

    /// Installs the event monitors and the launch settling. Call once the window and its views exist.
    public func start() {
        guard monitors.isEmpty, let window else { return }
        let down = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
            MainActor.assumeIsolated { if let self, event.window === self.window { self.mouseDown(atWindowPoint: event.locationInWindow) } }
            return event
        }
        let up = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseUp, .rightMouseUp, .otherMouseUp]) { [weak self] event in
            MainActor.assumeIsolated { if let self, event.window === self.window { self.mouseUp() } }
            return event
        }
        let keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let consumed = MainActor.assumeIsolated { () -> Bool in
                guard let self, event.window === self.window, event.keyCode == 53, event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty else { return false }
                return self.escapePressed()
            }
            return consumed ? nil : event
        }
        monitors = [down, up, keys].compactMap { $0 }
        observers.append(NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.windowBecameKey() }
        })
        settleLaunch()
    }

    /// A click at `point` (window coordinates). Outside the field, editing ends once the click is over.
    func mouseDown(atWindowPoint point: NSPoint) {
        guard let field = searchField else { return }
        // Inside the field by geometry, not by hit-testing: the clear button and the field editor are inside its frame, and a hit test answers with whatever internal view
        // the system built there. A click in the field is the user's own focus, whether or not the field was in use before it.
        if field.convert(field.bounds, to: nil).contains(point) { userFocusedSearch = true; return }
        guard isEditing else { return }
        endsAfterClick = true
    }

    func mouseUp() {
        guard endsAfterClick else { return }
        endsAfterClick = false
        // After the click's own handling: a row that was clicked has run, and a text field that was clicked has taken focus (then this is a no-op).
        Task { @MainActor [weak self] in self?.endEditing() }
    }

    /// Escape while the field is being edited. Returns true when it was handled (the event is consumed).
    func escapePressed() -> Bool {
        guard isEditing else { return false }
        switch SearchEscapeAction.forText(isEmpty: actions.text().isEmpty) {
        case .clearText:
            actions.clearText()
        case .endEditing:
            endEditing()
            actions.endSearch()
        }
        return true
    }

    private var keySettleDone = false

    /// The window became key. Only the first time is launch: SwiftUI assigns its default focus then. Later ones (he came back to the app, with the field in use by Tab or the
    /// keyboard) are not the coordinator's.
    func windowBecameKey() {
        guard !keySettleDone else { return }
        keySettleDone = true
        settleLaunch()
    }

    /// At launch AppKit or SwiftUI may hand the field focus (the first key view, a default focus); nobody asked for it. Taken back unless the user
    /// has put focus there.
    func settleLaunch() {
        guard !userFocusedSearch else { return }
        endEditing()
        Task { @MainActor [weak self] in
            await Task.yield()
            guard let self, !self.userFocusedSearch else { return }
            self.endEditing()
        }
    }
}

/// Makes the window's coordinator and keeps it for the shell: a background view, so it has the window once the view is in it.
private struct SearchFocusAnchor: NSViewRepresentable {
    let shell: Shell2

    func makeNSView(context: Context) -> NSView {
        let view = AnchorView()
        view.shell = shell
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}

    final class AnchorView: NSView {
        weak var shell: Shell2?
        private var coordinator: SearchFocusCoordinator?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window, let shell, coordinator == nil else { return }
            let models = shell.models
            let coordinator = SearchFocusCoordinator(window: window, actions: .init(
                text: { models.find.text },
                clearText: { models.navigator.clearSearchField(models.find) },
                endSearch: { models.navigator.clearSearch(models.find) }))
            self.coordinator = coordinator
            shell.searchFocus = coordinator
            // After the window's first layout: the field exists by then.
            DispatchQueue.main.async { MainActor.assumeIsolated { coordinator.start() } }
        }
    }
}

extension View {
    /// The Mac window's search focus rules (`SearchFocusCoordinator`), and the release of focus when a trip or a card opens.
    public func shell2SearchFocus(_ shell: Shell2) -> some View {
        modifier(Shell2SearchFocus(shell: shell))
    }
}

struct Shell2SearchFocus: ViewModifier {
    let shell: Shell2

    func body(content: Content) -> some View {
        let release = SearchFocusRelease(shell.navigator)
        content
            .background { SearchFocusAnchor(shell: shell) }
            // A trip or a card that opens (a result chosen, a pin, a library row) takes the keyboard from the field.
            .onChange(of: release) { old, new in
                if SearchFocusRelease.opened(from: old, to: new) { shell.searchFocus?.endEditing() }
            }
    }
}
#endif
