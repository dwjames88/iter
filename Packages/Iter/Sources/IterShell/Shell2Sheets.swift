import SwiftUI
import IterFeatures
import IterScreens

/// A New Trip request read off `AppNavigator.sheet`, identified by what it asks for so the sheet is one presentation.
struct NewTripRequest: Identifiable, Equatable {
    var templateID: String?
    var firstPlace: UUID?
    var id: String { (templateID ?? "-") + (firstPlace?.uuidString ?? "-") }
}

extension View {
    /// Presents what the panel asks for through `AppNavigator.sheet`: today New Trip, which Home's button and the place card's "New Trip…" ask
    /// for. The other requests (Change Dates, the place editor, import) are phase 2's and are not presented. Apply it to the view that
    /// presents sheets in the shell: on the iPhone, inside the panel's own sheet (a view cannot present two), on the iPad and the Mac, on the
    /// split view.
    public func shell2Sheets(_ shell: Shell2) -> some View { modifier(Shell2Sheets(shell: shell)) }
}

struct Shell2Sheets: ViewModifier {
    let shell: Shell2

    /// The request is read here, in `body`, so a change of `AppNavigator.sheet` re-evaluates it (a binding's getter is called by the sheet
    /// modifier outside the body's tracking and would never be seen to change).
    func body(content: Content) -> some View {
        let request: NewTripRequest? = if case .newTrip(let template, let place)? = shell.navigator.sheet { NewTripRequest(templateID: template, firstPlace: place) } else { nil }
        let binding = Binding<NewTripRequest?>(get: { request }, set: { new in
            if new == nil, case .newTrip? = shell.navigator.sheet { shell.navigator.sheet = nil }
        })
        return content.sheet(item: binding) { request in
            let sheet = NewTripSheet(library: shell.models.library, templateID: request.templateID, firstPlace: request.firstPlace) { id in
                shell.navigator.sheet = nil
                shell.navigator.showTrip(id)
            }
            #if os(iOS)
            NavigationStack { sheet }.presentationDetents([.large])
            #else
            sheet
            #endif
        }
    }
}

/// New Trip on the iPhone: the form fills the panel's own sheet, over the panel, with its own navigation bar (Cancel, Create). The panel's
/// sheet is always presented and cannot be dismissed, and a second sheet cannot be presented from it where a test (or a person) can see it,
/// so the one sheet changes what it holds, large (`AppNavigator.present` takes the detent there), and goes back to the panel when the request
/// does.
public struct Shell2NewTripCover: View {
    let shell: Shell2
    public init(shell: Shell2) { self.shell = shell }

    public var body: some View {
        if case .newTrip(let template, let place)? = shell.navigator.sheet {
            NavigationStack {
                NewTripSheet(library: shell.models.library, templateID: template, firstPlace: place) { id in
                    shell.navigator.sheet = nil
                    shell.navigator.showTrip(id)
                }
            }
            .background(.background)
            .transition(.move(edge: .bottom))
        }
    }
}
