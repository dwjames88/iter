import SwiftUI

/// A symbol, a word and a role colour (DESIGN 4.2): `Label` with the title-and-icon style. The same fit words in the plan
/// and in Go. The words are the vocabulary of 6.3 (`StatusWord`) and nothing else; meaning is never colour alone, so every
/// role has its own symbol.
public struct StatusLabel: View {
    public enum Role: Sendable, Hashable, CaseIterable {
        case ok, warning, danger, info

        /// `checkmark.circle`, `exclamationmark.triangle`, `xmark.octagon`, `info.circle`.
        public var symbol: String {
            switch self {
            case .ok: "checkmark.circle"
            case .warning: "exclamationmark.triangle"
            case .danger: "xmark.octagon"
            case .info: "info.circle"
            }
        }

        /// Primary text, `status/warning`, `status/danger`, secondary text. The two role colours resolve their Increase
        /// Contrast values; the other two are the system's vibrant text styles, because a status sits on a glass panel
        /// (DESIGN 5.1: text on glass is `.primary` and `.secondary`).
        var style: AnyShapeStyle {
            switch self {
            case .ok: AnyShapeStyle(IterText.primary)
            case .warning: AnyShapeStyle(IterTone.warning)
            case .danger: AnyShapeStyle(IterTone.danger)
            case .info: AnyShapeStyle(IterText.secondary)
            }
        }

        /// Semibold for warning and danger.
        var weight: Font.Weight { self == .warning || self == .danger ? .semibold : .regular }
    }

    /// `footnote` on timeline rows; `headline` in the Go tray and on the Lock Screen.
    public enum Size: Sendable, Hashable {
        case footnote, headline

        var font: Font { self == .footnote ? IterFont.footnote : IterFont.headline }
    }

    public let role: Role
    public let title: String
    public var size: Size

    public init(role: Role, title: String, size: Size = .footnote) {
        self.role = role
        self.title = title
        self.size = size
    }

    public init(_ word: StatusWord, size: Size = .footnote, locale: Locale = .current) {
        self.init(role: word.role, title: word.text(locale: locale), size: size)
    }

    public var body: some View {
        Label(title, systemImage: role.symbol)
            .labelStyle(StatusLabelStyle())
            .font(size.font.weight(role.weight))
            .foregroundStyle(role.style)
            // The symbol follows the text size; the word never truncates (a status is a fact, not a decoration).
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Title and icon with the icon leading and a 4 pt gap: the system's title-and-icon style leaves a wide one on the Mac.
struct StatusLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            configuration.icon
            configuration.title
        }
    }
}
