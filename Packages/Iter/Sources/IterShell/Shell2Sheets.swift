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

    private var newTrip: Binding<NewTripRequest?> {
        Binding(get: {
            if case .newTrip(let template, let place)? = shell.navigator.sheet { NewTripRequest(templateID: template, firstPlace: place) } else { nil }
        }, set: { request in
            if request == nil, case .newTrip? = shell.navigator.sheet { shell.navigator.sheet = nil }
        })
    }

    func body(content: Content) -> some View {
        content.sheet(item: newTrip) { request in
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
