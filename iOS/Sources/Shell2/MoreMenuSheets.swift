import SwiftUI
import IterFeatures
import IterScreens
import IterShell

// The More menu beside the search field (the circle on Home and on every page that shows the field) held four buttons that did nothing. The menu is now what
// the iPhone can do: Settings and Sources & Credits are the iPhone app's own screens, presented here as sheets the way the new shell presents its other sheets
// (over the panel, from inside the panel's sheet); Import… is the Sharing center's file importer and its Merge / Import as Copy choice. Score Legend has no
// screen on the iPhone or the iPad (only the Mac's sidebar draws one), so it is not in the menu. An item without an action is not drawn, and a menu without
// items is not drawn either.

/// Presents what the More menu opens. Made once with the shell and shared through the environment; the field's menu reads `actions` from it.
@MainActor @Observable
final class MoreMenuPresenter {
    enum Sheet: Hashable, Identifiable {
        case settings, sources
        var id: Self { self }
    }

    var sheet: Sheet?
    /// The iPhone app's old shell: it owns the Settings model the existing Settings screens read. Nil where there is none (a test), and then Settings and Sources & Credits
    /// are not in the menu.
    let legacy: IOSShell?
    /// The file importer over the new shell's own library, so an import shows in the screens the new shell draws.
    let sharing: SharingCenter

    init(library: LibraryModel, legacy: IOSShell?) {
        self.legacy = legacy
        sharing = SharingCenter(library: library)
    }

    var actions: PanelMoreActions {
        var actions = PanelMoreActions(importTrips: { [self] in sharing.beginImport() })
        if legacy != nil {
            actions.settings = { [self] in sheet = .settings }
            actions.sourcesAndCredits = { [self] in sheet = .sources }
        }
        return actions   // no Score Legend: no screen of that name exists on the iPhone or the iPad
    }
}

extension EnvironmentValues {
    @Entry var morePresenter: MoreMenuPresenter? = nil
}

extension View {
    /// Presents Settings, Sources & Credits and the importer for the More menu. Without a presenter in the environment it does nothing, and the menu has no items.
    func moreMenuSheets() -> some View { modifier(MoreMenuSheets()) }
}

struct MoreMenuSheets: ViewModifier {
    @Environment(\.morePresenter) private var presenter

    func body(content: Content) -> some View {
        if let presenter {
            content
                .sheet(item: Binding(get: { presenter.sheet }, set: { presenter.sheet = $0 })) { sheet in
                    if let legacy = presenter.legacy { MoreMenuSheetContent(sheet: sheet, legacy: legacy) { presenter.sheet = nil } }
                }
                .sharingFlows(presenter.sharing)
        } else {
            content
        }
    }
}

/// Settings, or Sources & Credits on its own, in a stack of its own with Done (the old shell's Settings sheet is the same).
struct MoreMenuSheetContent: View {
    let sheet: MoreMenuPresenter.Sheet
    let legacy: IOSShell
    let done: () -> Void

    var body: some View {
        NavigationStack {
            Group {
                switch sheet {
                case .settings: IOSSettingsScreen(shell: legacy)
                case .sources: IOSSourcesSettings(model: legacy.settings)
                }
            }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", action: done) } }
        }
    }
}
