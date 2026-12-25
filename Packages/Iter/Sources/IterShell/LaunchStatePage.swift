import SwiftUI
import IterUI

/// The launch's waiting page (DESIGN 2.11, R19-12): a full page on the paper ground in the store failure view's layout, with a system
/// indeterminate `ProgressView` and no Cancel button. VoiceOver reads the title, then the body. "Opening Your Library" has no body;
/// "Updating Your Library", from the moment the opener reports an older library, has the backup sentence.
public struct LaunchStatePage: View {
    public static let openingTitle = "Opening Your Library"
    public static let updatingTitle = "Updating Your Library"
    public static let updatingMessage = "Iter backs up your library, then updates it for this version. Keep Iter open until it finishes."

    /// The page of the `updating` phase.
    public static func updating() -> LaunchStatePage { LaunchStatePage(title: updatingTitle, message: updatingMessage) }

    public let title: String
    public let message: String?

    public init(title: String = LaunchStatePage.openingTitle, message: String? = nil) {
        self.title = title
        self.message = message
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: IterSpace.lg) {
            HStack(alignment: .top, spacing: IterSpace.md) {
                ProgressView()
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: IterSpace.sm) {
                    Text(title).font(IterFont.titleSection)
                    if let message { Text(message).fixedSize(horizontal: false, vertical: true) }
                }
            }
        }
        .padding(IterSpace.sheet)
        .frame(maxWidth: 640, maxHeight: .infinity, alignment: .center)
        .frame(maxWidth: .infinity)
        .background(IterColor.backgroundWindow)
    }
}

/// What the window shows before the open has taken longer than the delay: the ground and nothing else.
public struct LaunchGround: View {
    public init() {}
    public var body: some View { IterColor.backgroundWindow.ignoresSafeArea() }
}
