import SwiftUI
import UIKit
import IterFeatures
import IterScreens

/// Undo in the new iPhone and iPad shells (DESIGN section 8, Edit; R14-3: an edit is undone in the window that made it). The library registers each edit on the window's undo
/// manager (`Shell2.adoptUndoManager`); three things let a person reach it:
///
/// - a finger: the old shell's Undo toast (`PhoneUndoToast`, as it is) after every undoable edit, here named by the step's own name ("Move to Day", "Remove from Trip");
/// - a shake: UIKit looks for the undo manager from the first responder up the chain, and a SwiftUI shell has no first responder of its own, so `UndoRouteView` is one;
/// - a hardware keyboard: ⌘Z and ⇧⌘Z, as key commands of that same responder.
@MainActor @Observable
final class ShellUndo {
    let library: LibraryModel
    let toast: PhoneUndoToast
    @ObservationIgnored private nonisolated(unsafe) var observer: (any NSObjectProtocol)?
    /// The window's manager, held: the store keeps its undo manager weakly, so an edit registers only for as long as something holds the manager it was given.
    @ObservationIgnored private var held: UndoManager?

    init(library: LibraryModel, lifetime: Duration = .seconds(6)) {
        self.library = library
        toast = PhoneUndoToast(library: library, lifetime: lifetime)   // gives the library a manager of its own when no window has given one
        observer = NotificationCenter.default.addObserver(forName: .NSUndoManagerDidCloseUndoGroup, object: nil, queue: .main) { [weak self] note in
            let manager = note.object as? UndoManager
            let discarded = note.userInfo?["NSUndoManagerGroupIsDiscardableKey"] as? Bool == true   // an empty group is closed and thrown away: no edit
            MainActor.assumeIsolated { if !discarded { self?.groupClosed(in: manager) } }
        }
    }

    /// The window gave the library its manager (`Shell2.adoptUndoManager`): keep it for as long as the shell lives. A nil changes nothing.
    func hold(_ manager: UndoManager?) {
        if let manager { held = manager }
    }

    deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }

    /// A top-level undo group closed on the library's manager: an edit was made and can be taken back. Taking it back (or putting it back) closes groups too, and is not an edit.
    /// A group closed inside another (a step grouped by hand inside the event's own) is part of that one: the toast waits for the outermost.
    func groupClosed(in manager: UndoManager?) {
        guard let manager, manager === library.undoManager, manager.groupingLevel == 0, !manager.isUndoing, !manager.isRedoing, manager.canUndo else { return }
        let name = manager.undoActionName
        guard !name.isEmpty else { return }
        toast.show(name)
    }
}

// MARK: - The environment, and the one modifier the panels take

private struct ShellUndoKey: EnvironmentKey {
    static let defaultValue: ShellUndo? = nil
}

extension EnvironmentValues {
    /// The window's undo surface, given by `Shell2Root`; nil in a view drawn on its own.
    var shellUndo: ShellUndo? {
        get { self[ShellUndoKey.self] }
        set { self[ShellUndoKey.self] = newValue }
    }
}

extension View {
    /// The panel's undo: the toast over its foot and the responder behind it. Nothing without a `ShellUndo` in the environment.
    func shellUndo() -> some View { modifier(ShellUndoSurface()) }
}

private struct ShellUndoSurface: ViewModifier {
    @Environment(\.shellUndo) private var undo

    func body(content: Content) -> some View {
        if let undo {
            content
                .background { UndoRoute(library: undo.library, edits: undo.toast.current?.id).allowsHitTesting(false).accessibilityHidden(true) }
                .phoneUndoToast(undo.toast)
        } else {
            content
        }
    }
}

// MARK: - The responder

/// The responder UIKit finds undo through. `edits` changes with each toast, so a view update follows every edit and asks for the focus again.
struct UndoRoute: UIViewRepresentable {
    let library: LibraryModel
    var edits: UUID?

    func makeUIView(context: Context) -> UndoRouteView {
        UndoRouteView { [weak library] in library?.undoManager }
    }

    func updateUIView(_ view: UndoRouteView, context: Context) { view.claimSoon() }
}

/// An invisible view that is the window's first responder whenever nothing else is (a text input has its own focus, and its own undo), whose undo manager is the library's, and whose key
/// commands are ⌘Z and ⇧⌘Z. UIKit's shake to undo, and a hardware keyboard's undo, walk up the responder chain from the first responder and use the first undo manager they find
/// (`UIResponder.undoManager`); with no first responder they find none, which is what a SwiftUI shell has by default.
final class UndoRouteView: UIView {
    private let provider: () -> UndoManager?
    private var observers: [any NSObjectProtocol] = []

    init(manager: @escaping () -> UndoManager?) {
        provider = manager
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        backgroundColor = .clear
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var canBecomeFirstResponder: Bool { true }

    /// The library's manager, which is the window's when the window has given it, whatever the responder chain above would say.
    override var undoManager: UndoManager? { provider() ?? super.undoManager }

    // MARK: Key commands

    override var keyCommands: [UIKeyCommand]? {
        [UIKeyCommand(input: "z", modifierFlags: .command, action: #selector(undoStep)),
         UIKeyCommand(input: "z", modifierFlags: [.command, .shift], action: #selector(redoStep))]
    }

    @objc func undoStep() { if let manager = provider(), manager.canUndo { manager.undo() } }
    @objc func redoStep() { if let manager = provider(), manager.canRedo { manager.redo() } }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        switch action {
        case #selector(undoStep): provider()?.canUndo ?? false
        case #selector(redoStep): provider()?.canRedo ?? false
        default: super.canPerformAction(action, withSender: sender)
        }
    }

    // MARK: Focus

    /// The moments the focus may have been let go of: a text input ended editing, the app came back, the window became key. Each asks again; none takes a focus that is held.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        for token in observers { NotificationCenter.default.removeObserver(token) }
        observers = []
        guard window != nil else { return }
        let names = [UITextField.textDidEndEditingNotification, UITextView.textDidEndEditingNotification, UIApplication.didBecomeActiveNotification, UIWindow.didBecomeKeyNotification]
        for name in names {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.claimSoon() }
            })
        }
        claimSoon()
    }

    /// After the update or the event that asked, never inside it (a `becomeFirstResponder()` inside a view update does not return on iOS 26.5: the update re-enters itself).
    func claimSoon() {
        DispatchQueue.main.async { [weak self] in self?.claim() }
    }

    /// Takes the focus when nothing else holds it. False when something else does (a text input being edited), when the window is not key, or when the view is not in a window.
    @discardableResult
    func claim() -> Bool {
        guard let window else { return false }
        if isFirstResponder { return true }
        if holds(window) { return false }
        return becomeFirstResponder()
    }

    /// Whether any other view under `root` is the first responder.
    private func holds(_ root: UIView) -> Bool {
        if root !== self, root.isFirstResponder { return true }
        return root.subviews.contains { holds($0) }
    }
}
