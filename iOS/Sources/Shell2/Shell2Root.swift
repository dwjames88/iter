import SwiftUI
import IterFeatures
import IterShell

/// The root of `-IterShell new`: the phone or the pad layout of the same models, with the launch clock format applied.
struct Shell2Root: View {
    /// The old shell: it holds the container the app launched with, and the rig's content-ready line reads its find and trip (Rig/).
    let old: IOSShell
    /// Made once, when the window first appears: SwiftUI may rebuild this struct often, and a second `Shell2` would run the launch
    /// switches (a search) a second time.
    @State private var shell: Shell2?
    /// What the More menu beside the search field opens; made with the shell, over its library.
    @State private var more: MoreMenuPresenter?
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// The window's undo manager, which the library registers its edits on: shake to undo and the iPad's ⌘Z reach it.
    @Environment(\.undoManager) private var undoManager

    var body: some View {
        if let shell {
            Group {
                switch ShellLayout.resolve(isPad: UIDevice.current.userInterfaceIdiom == .pad, horizontalSizeClass: sizeClass) {
                case .phone: PhoneShell2(shell: shell)
                case .pad: PadShell2(shell: shell)
                }
            }
            .environment(\.locale, shell.models.container.options.clockLocale)
            .environment(\.morePresenter, more)
            .onAppear { shell.adoptUndoManager(undoManager) }
            .onChange(of: undoManager) { _, manager in shell.adoptUndoManager(manager) }
            .task {
                #if DEBUG || ITER_RIG
                IOSRig.rootAppeared(old)   // the rig's content-ready line (Rig/), read from the old shell's own find and trip
                #endif
            }
        } else {
            Color.clear.onAppear {
                let made = Shell2(container: old.container)
                more = MoreMenuPresenter(library: made.models.library, legacy: old)
                shell = made
            }
        }
    }
}
