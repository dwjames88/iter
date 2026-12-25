import SwiftUI
import IterFeatures
import IterModel
import IterUI

// The pieces every panel screen shares: the top row (search field and More), the bar of a pushed level, the sample row, the offline row
// and a section header. All are CONTENT: plain fills on the system sheet, sidebar or inspector, never glass (DESIGN 2, G5).

/// The symbol for sample data: the flask of DESIGN 2.1, with the older test tube where this system has no flask.
enum PanelSymbol {
    static let flask: String = {
        #if canImport(UIKit)
        UIImage(systemName: "flask") != nil ? "flask" : "testtube.2"
        #else
        NSImage(systemSymbolName: "flask", accessibilityDescription: nil) != nil ? "flask" : "testtube.2"
        #endif
    }()
}

// MARK: - Top row

/// The search field's prompt (DESIGN 2.1, R7-1): one string at every detent, on the iPhone, the iPad and the Mac, and in Go's search row
/// (Home over the tray), never shortened. The Panel's own row, the iPhone sheet's hosted bar and the Mac sidebar's field all read it here.
public enum PanelSearchPrompt {
    public static func text(locale: Locale) -> String {
        String(localized: "Search or plan a trip", locale: locale, comment: "The search field's prompt: one string at every detent and on every platform")
    }
}

/// The search field and, trailing, More or Cancel (DESIGN 2.1, 2.2). The field fills the row, then 8, then a circle. On the iPhone the
/// shell may put the system search field in the sheet instead (`.searchable`, or the hosted bar of overrule 5) and hide this one with
/// `PanelRoot(showsSearchRow: false)`; the rest of the panel does not change.
struct PanelSearchRow: View {
    enum Trailing { case more, cancel }

    @Bindable var find: FindModel
    var trailing: Trailing
    /// The field took focus: Suggestions come up and the sheet goes large.
    var onFocus: () -> Void
    /// Return in the field.
    var onSubmit: () -> Void
    /// The clear (x) button.
    var onClear: () -> Void
    /// Cancel.
    var onCancel: () -> Void

    @FocusState private var focused: Bool
    @Environment(\.rendersFieldsAsText) private var rendersAsText
    @Environment(\.locale) private var locale

    private var prompt: String { PanelSearchPrompt.text(locale: locale) }

    var body: some View {
        HStack(spacing: 8) {
            field
            switch trailing {
            case .more: moreMenu
            case .cancel: cancelButton
            }
        }
        .frame(minHeight: PanelMetrics.topRowHeight)
        .padding(.horizontal, PanelMetrics.margin)
    }

    private var field: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(IterFont.body).foregroundStyle(IterText.secondary).accessibilityHidden(true)
            if rendersAsText {
                // Snapshot renders draw a field as plain text (the harness flag), so the pixels do not depend on a text engine's timing.
                Text(find.text.isEmpty ? prompt : find.text).font(IterFont.body)
                    .foregroundStyle(find.text.isEmpty ? IterText.secondary : IterText.primary).lineLimit(1)
                Spacer(minLength: 0)
            } else {
                TextField(prompt, text: $find.text)
                    .font(IterFont.body)
                    .focused($focused)
                    .submitLabel(.search)
                    .onSubmit(onSubmit)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
            }
            if !find.text.isEmpty {
                Button(action: onClear) {
                    Image(systemName: "xmark.circle.fill").font(IterFont.body).foregroundStyle(IterText.secondary).panelHitArea()
                }
                .buttonStyle(.plain)
                .accessibilityLabel(String(localized: "Clear search", locale: locale, comment: "VoiceOver: the clear button in the search field"))
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: PanelMetrics.fieldHeight)
        .background(ModuleFill(), in: .capsule)
        .contentShape(.capsule)
        .onChange(of: focused) { _, isFocused in if isFocused { onFocus() } }
        .accessibilityElement(children: .contain)
    }

    private var moreMenu: some View {
        PanelCircleMenu(systemImage: "ellipsis", label: String(localized: "More", locale: locale, comment: "VoiceOver: the More menu beside the search field")) {
            PanelMoreMenuItems()
        }
    }

    private var cancelButton: some View {
        Button(action: onCancel) {
            Text("Cancel").font(IterFont.body).foregroundStyle(IterText.primary)
                .frame(minHeight: PanelMetrics.target)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// What each item of the More menu beside the search field does. The shell that draws the field hands these in; an item with no action is not in the
/// menu, so nothing in it is dead (REVIEW-12 finding 7).
public struct PanelMoreActions {
    public var settings: (() -> Void)?
    public var sourcesAndCredits: (() -> Void)?
    public var scoreLegend: (() -> Void)?
    public var importTrips: (() -> Void)?

    public init(settings: (() -> Void)? = nil, sourcesAndCredits: (() -> Void)? = nil, scoreLegend: (() -> Void)? = nil, importTrips: (() -> Void)? = nil) {
        self.settings = settings
        self.sourcesAndCredits = sourcesAndCredits
        self.scoreLegend = scoreLegend
        self.importTrips = importTrips
    }

    public var isEmpty: Bool { settings == nil && sourcesAndCredits == nil && scoreLegend == nil && importTrips == nil }
}

/// The items of the More menu beside the search field. Public so a shell that draws its own field (the iPhone sheet's navigation bar) shows
/// the same menu.
public struct PanelMoreMenuItems: View {
    @Environment(\.locale) private var locale

    /// One item of the menu: the words, the symbol, what it is, and what it does.
    struct Item {
        enum Kind: Equatable { case settings, sourcesAndCredits, scoreLegend, importTrips }
        var kind: Kind
        var title: String
        var symbol: String
        var action: () -> Void
    }

    let actions: PanelMoreActions

    public init(actions: PanelMoreActions = PanelMoreActions()) { self.actions = actions }

    /// The items the menu draws, in order: those with an action. The test reads the same list.
    static func items(actions: PanelMoreActions, locale: Locale) -> [Item] {
        var items: [Item] = []
        if let action = actions.settings { items.append(Item(kind: .settings, title: String(localized: "Settings", locale: locale), symbol: "gearshape", action: action)) }
        if let action = actions.sourcesAndCredits {
            items.append(Item(kind: .sourcesAndCredits, title: String(localized: "Sources & Credits", locale: locale), symbol: "list.bullet.rectangle", action: action))
        }
        if let action = actions.scoreLegend { items.append(Item(kind: .scoreLegend, title: String(localized: "Score Legend", locale: locale), symbol: "chart.bar", action: action)) }
        if let action = actions.importTrips { items.append(Item(kind: .importTrips, title: String(localized: "Import…", locale: locale), symbol: "square.and.arrow.down", action: action)) }
        return items
    }

    public var body: some View {
        ForEach(Self.items(actions: actions, locale: locale), id: \.title) { item in
            Button(item.title, systemImage: item.symbol, action: item.action)
        }
    }
}

/// The items of a trip's More menu, public for the same reason: the iPhone sheet's and the iPad inspector's bars draw the menu themselves.
public struct PanelTripMenuItems: View {
    @Environment(\.locale) private var locale

    /// One item of the menu: the words, the symbol, whether it destroys, and what it is (Trip Settings, the rest).
    struct Item: Equatable {
        enum Kind: Equatable { case tripSettings, duplicate, moveToFolder, delete }
        var kind: Kind
        var title: String
        var symbol: String
        var isDestructive = false
    }

    /// Opens Trip Settings. Where Trip Settings cannot open (no costs store: every live library today) this is nil, and the menu holds Duplicate, Move to Folder and Delete: Rename,
    /// Change Dates and Set Start Place, which Trip Settings absorbs, are not offered where nothing answers them (G-B brings them back through Trip Settings). With it the menu holds
    /// Trip Settings…, Duplicate, Move to Folder and Delete (DESIGN 2.5 Bar, 2.13).
    let onTripSettings: (() -> Void)?
    /// The window's models and the trip the menu is for: what Duplicate, Move to Folder and Delete act on. A menu made with neither draws only what needs none (Trip Settings).
    let models: PanelModels?
    let trip: UUID?

    public init(onTripSettings: (() -> Void)? = nil, models: PanelModels? = nil, trip: UUID? = nil) {
        self.onTripSettings = onTripSettings
        self.models = models
        self.trip = trip
    }

    /// What every caller of the menu passes as `onTripSettings` (PanelRoot's bar, the iPhone page's and the iPad inspector's toolbars): the navigator's `openTripSettings` for the open trip, or nil where there is no trip or no costs store. The one place that decides.
    @MainActor public static func opener(models: PanelModels, trip: UUID?) -> (() -> Void)? {
        guard let trip, models.navigator.hasCostsStore else { return nil }
        return { models.navigator.openTripSettings(trip: trip) }
    }

    /// The items the menu draws, in order; the test reads the same list.
    static func items(hasTripSettings: Bool, locale: Locale) -> [Item] {
        let rest = [Item(kind: .duplicate, title: String(localized: "Duplicate", locale: locale), symbol: "plus.square.on.square"),
                    Item(kind: .moveToFolder, title: String(localized: "Move to Folder", locale: locale), symbol: "folder"),
                    Item(kind: .delete, title: String(localized: "Delete", locale: locale), symbol: "trash", isDestructive: true)]
        guard hasTripSettings else { return rest }
        return [Item(kind: .tripSettings, title: String(localized: "Trip Settings…", locale: locale, comment: "The trip's More menu: opens Trip Settings"), symbol: "slider.horizontal.3")] + rest
    }

    private var actions: TripMenuActions? {
        guard let models, let trip else { return nil }
        return TripMenuActions(models: models, tripID: trip)
    }

    public var body: some View {
        ForEach(Self.items(hasTripSettings: onTripSettings != nil, locale: locale), id: \.title) { item in
            switch item.kind {
            case .tripSettings:
                Button(item.title, systemImage: item.symbol) { onTripSettings?() }
            case .duplicate:
                if let actions { Button(item.title, systemImage: item.symbol) { actions.duplicate() } }
            case .moveToFolder:
                if let actions { moveToFolder(item, actions) }
            case .delete:
                if let actions { Button(item.title, systemImage: item.symbol, role: .destructive) { actions.requestDelete() } }
            }
        }
    }

    /// The folders by name under "No Folder", a check on the trip's own.
    @ViewBuilder private func moveToFolder(_ item: Item, _ actions: TripMenuActions) -> some View {
        let current = actions.currentFolder
        Menu {
            Button { actions.move(toFolder: nil) } label: { Label(TripMenuActions.Words.noFolder, systemImage: current == nil ? "checkmark" : "") }
            ForEach(actions.folders) { folder in
                Button { actions.move(toFolder: folder.id) } label: { Label(folder.name, systemImage: current == folder.id ? "checkmark" : "") }
            }
        } label: { Label(item.title, systemImage: item.symbol) }
    }
}

// MARK: - Bar of a pushed level

/// The bar of a pushed level: Back at the leading edge, the level's own buttons at the trailing edge, as 44 pt circles (28 on the Mac)
/// filled with the control fill. The root page of a trip in the inspector has no stack to go back in, so it shows Close in Back's place
/// and never both (R3's own reasoning, DESIGN 2.4 chrome). A title shows between them when the detent leaves no room for the level's own
/// name (the place card and the trip at small). The same bar in the iPhone sheet, the iPad sidebar, the Mac docked card and the
/// inspector, so the screens draw the same everywhere; a shell that wants the system navigation bar hides it with `PanelRoot(showsBars: false)`.
struct PanelBar<Trailing: View>: View {
    var showsBack: Bool = true
    /// Close, in Back's place, for the page that is the root of its stack.
    var showsClose = false
    var title: String?
    var onBack: () -> Void
    var onClose: () -> Void = {}
    @ViewBuilder var trailing: Trailing

    @Environment(\.locale) private var locale

    var body: some View {
        HStack(spacing: 8) {
            if showsClose {
                PanelCircleButton(systemImage: "xmark", label: String(localized: "Close", locale: locale, comment: "VoiceOver: close the open trip"), action: onClose)
            } else if showsBack {
                PanelCircleButton(systemImage: "chevron.left", label: String(localized: "Back", locale: locale, comment: "VoiceOver: back one level"), action: onBack)
            }
            if let title {
                Text(title).font(IterFont.headline).foregroundStyle(IterText.primary).lineLimit(1).accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 0)
            trailing
        }
        .padding(.horizontal, PanelMetrics.margin)
        .frame(minHeight: PanelMetrics.barHeight)
    }
}

/// A round plain button of the panel: a symbol on the control fill.
struct PanelCircleButton: View {
    var systemImage: String
    var label: String
    var action: () -> Void = {}

    var body: some View {
        Button(action: action) { Image(systemName: systemImage) }
            .buttonStyle(PanelCircleStyle())
            .accessibilityLabel(label)
    }
}

/// The round Share button of a place or a stop: the system's share sheet for the place's Apple Maps page (a link: nothing of the place is stored), drawn as `PanelCircleButton`.
/// With no card to share yet (the card is read as the level appears) it is the same circle, not pressable.
struct PanelCircleShare: View {
    var url: URL?
    var subject: String
    var label: String

    var body: some View {
        if let url {
            ShareLink(item: url, subject: Text(subject)) { Image(systemName: "square.and.arrow.up") }
                .buttonStyle(PanelCircleStyle())
                .accessibilityLabel(label)
                .iterProbe("bar.share")
        } else {
            PanelCircleButton(systemImage: "square.and.arrow.up", label: label).disabled(true).iterProbe("bar.share.disabled")
        }
    }
}

/// A round menu button of the panel, drawn like `PanelCircleButton`. Public so a shell that draws its own field (the iPhone sheet's) shows
/// the same More circle as the Panel's row.
public struct PanelCircleMenu<Content: View>: View {
    var systemImage: String
    var label: String
    @ViewBuilder var content: Content

    public init(systemImage: String, label: String, @ViewBuilder content: () -> Content) {
        self.systemImage = systemImage
        self.label = label
        self.content = content()
    }

    public var body: some View {
        Menu { content } label: { Image(systemName: systemImage) }
            .menuStyle(.button).buttonStyle(PanelCircleStyle()).menuIndicator(.hidden)
            .accessibilityLabel(label)
    }
}

// The panel's buttons are drawn by button styles, never by a background on a label: a menu draws its label in a layer of its own, and a
// translucent fill inside it is drawn twice (the kit's action tile does the same, for the same reason).

/// A symbol in a 44 pt circle (28 on the Mac) on the control fill.
struct PanelCircleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        // The circle is a fixed 44 pt target, so its symbol stops growing with the text where it would outgrow it.
        configuration.label.font(IterFont.body.weight(.semibold)).dynamicTypeSize(...DynamicTypeSize.xxxLarge).foregroundStyle(IterText.primary)
            .frame(width: PanelMetrics.circle, height: PanelMetrics.circle)
            .background(ModuleFill(), in: .circle)
            .contentShape(.circle)
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

/// A capsule button: the prominent one is `accent/emphasis` with an `accent/onAccent` label, the other the control fill with a primary one.
/// `width` is the least width (Navigate is 124, Start Trip 112; a larger text grows it, a label is never cut); `fills` takes the width it is
/// given; otherwise it is as wide as its label. Never under 44 pt high (28 on the Mac); the label's type is the caller's.
struct PanelCapsuleStyle: ButtonStyle {
    var isProminent = false
    var width: CGFloat?
    var fills = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isProminent ? AnyShapeStyle(IterTone.onAccent) : AnyShapeStyle(IterText.primary))
            .padding(.horizontal, fills ? 8 : 12)
            .frame(minWidth: width, maxWidth: fills ? .infinity : nil, minHeight: PanelMetrics.target)
            .background(isProminent ? AnyShapeStyle(IterTone.accentEmphasis) : AnyShapeStyle(ModuleFill()), in: .capsule)
            .contentShape(.capsule)
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

/// A filter or menu chip of Results: a capsule 36 high (24 on the Mac) on the control fill, in a 44 pt touch area; selected, an ink outline.
struct PanelChipStyle: ButtonStyle {
    var isSelected = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(IterFont.subheadline.weight(.medium)).foregroundStyle(IterText.primary)
            .padding(.horizontal, 12)
            .frame(minHeight: PanelChipStyle.height)
            .background(ModuleFill(), in: .capsule)
            .overlay { if isSelected { Capsule().strokeBorder(IterTone.ink, lineWidth: IterStroke.regular) } }
            .frame(minHeight: PanelMetrics.target)
            .contentShape(.rect)
            .opacity(configuration.isPressed ? 0.8 : 1)
    }

    static var height: CGFloat {
        #if os(macOS)
        24
        #else
        36
        #endif
    }
}

// MARK: - Lines

/// One footnote line of state: the flask and "Sample data · scores are made up", the wifi-slash and "Offline. Showing saved data.", or a
/// model's notice word for word ("Offline. Suggestions come from your library."). 26 high; the caller supplies the margins.
struct PanelNote: View {
    var text: Text
    var systemImage: String?

    var body: some View {
        Group {
            if let systemImage { Label { text } icon: { Image(systemName: systemImage) } } else { text }
        }
        .font(IterFont.footnote)
        .foregroundStyle(IterText.secondary)
        .frame(maxWidth: .infinity, minHeight: PanelMetrics.noteHeight, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// The notes that belong to the whole panel (DESIGN 2.1, 2.11): sample data, offline. A pushed card or trip carries no sample note.
struct PanelStateNotes: View {
    var models: PanelModels
    var showsSample = true

    var body: some View {
        if showsSample, models.isSample { PanelNote(text: Text("Sample data · scores are made up"), systemImage: PanelSymbol.flask) }
        if models.isOffline { PanelNote(text: Text("Offline. Showing saved data."), systemImage: "wifi.slash") }
    }
}

/// A section's header with an optional text button trailing ("See All", "Clear") and, before it, an optional capsule button (Trips' New
/// Trip). On the iPhone Home it is `headline` over `subheadline` (`.section`); in a list (the sidebar, Suggestions) it is `footnote`
/// semibold in secondary, 28 high (`.list`). The text button's touch area is the full target whatever the line's height.
struct PanelSectionHeader: View {
    enum Style { case section, list }

    /// A labelled capsule beside the title's trailing text: a symbol and its words on the kit's chip (control fill, ink label, one line at every
    /// type size), as the category chips beside it (DESIGN 2.1, frame 02: Trips' New Trip).
    struct Action {
        var title: String
        var systemImage: String
        var perform: () -> Void
    }

    var title: String
    var style: Style = .section
    var trailing: String?
    var trailingLabel: String?
    var action: () -> Void = {}
    var capsule: Action?

    @Environment(\.dynamicTypeSize) private var typeSize

    /// From the first accessibility type size the header stacks (see `body`): the capsule, if any, has a row of its own.
    static func stacks(at size: DynamicTypeSize) -> Bool { size.isAccessibilitySize }

    private var titleText: some View {
        Text(title).font(style == .section ? IterFont.headline : IterFont.footnoteSemibold)
            .foregroundStyle(style == .section ? IterText.primary : IterText.secondary).accessibilityAddTraits(.isHeader)
    }

    private var trailingButton: some View {
        Button(action: action) {
            Text(trailing ?? "").font(style == .section ? IterFont.subheadline : IterFont.footnote).foregroundStyle(IterText.secondary)
                .lineLimit(1).fixedSize(horizontal: true, vertical: false).panelHitArea()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(trailingLabel ?? trailing ?? "")
    }

    private func capsuleButton(_ capsule: Action) -> some View {
        Button(action: capsule.perform) {
            Label(capsule.title, systemImage: capsule.systemImage).lineLimit(1).fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(PanelChipStyle())
    }

    var body: some View {
        Group {
            if Self.stacks(at: typeSize) {
                // From accessibility1 the title, "See All" and the capsule do not share a line: the title and "See All" keep their row (a
                // title never breaks inside a word, and "See All" is one line; where the two cannot share a line "See All" goes under the
                // title), and the capsule, one line, 44 pt to touch, stands under them, leading-aligned.
                VStack(alignment: .leading, spacing: 4) {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline) {
                            titleText.lineLimit(1).fixedSize(horizontal: true, vertical: false)
                            Spacer(minLength: 8)
                            if trailing != nil { trailingButton }
                        }
                        VStack(alignment: .leading, spacing: 0) {
                            titleText.fixedSize(horizontal: false, vertical: true)
                            if trailing != nil { trailingButton }
                        }
                    }
                    if let capsule { capsuleButton(capsule) }
                }
            } else {
                HStack(alignment: .firstTextBaseline) {
                    titleText
                    Spacer(minLength: 8)
                    if let capsule {
                        capsuleButton(capsule).padding(.trailing, trailing == nil ? 0 : 4)
                    }
                    if trailing != nil { trailingButton }
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: style == .list ? PanelMetrics.listHeaderHeight : nil, alignment: .leading)
        .padding(.horizontal, PanelMetrics.margin)
    }
}

// MARK: - Dividers

/// The hairline between two rows on the iPhone, from the text column's leading edge (36 pt circle, 12, then the text) to the margin, at every
/// text size. After a place row (`PlaceRowView`) that edge moves with its circle: fixed from `accessibility1`, gone from `accessibility3`.
struct RowDivider: View {
    /// The row above is a place row: Home's saved places and Results.
    var afterPlaceRow = false

    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .headline) private var circle = PanelMetrics.symbolCircle

    var body: some View {
        let inset = afterPlaceRow ? PlaceRowView.textInset(style: .phone, typeSize: typeSize, circle: circle) : circle + PanelMetrics.symbolGap
        Rectangle().fill(IterTone.separator).frame(height: IterStroke.hairline)
            .padding(.leading, PanelMetrics.margin + inset)
            .padding(.trailing, PanelMetrics.margin)
            .accessibilityHidden(true)
    }
}

/// A row full-bleed to the margins: the rows of the kit draw their own content edge to edge, so the screen supplies the margins.
extension View {
    func panelRowMargins() -> some View { padding(.horizontal, PanelMetrics.margin) }
}

extension View {
    /// Lets a small control (a text button, the field's clear button) be tapped over `PanelMetrics.target`, without taking any room: the
    /// drawing stays where it is and its tappable area reaches `hitSlop` past it on every side.
    func panelHitArea() -> some View { contentShape(.rect.inset(by: -PanelMetrics.hitSlop)) }
}

extension PanelScreen {
    /// The trip whose page this is; nil for every other screen (only a trip's page has the More menu).
    var openTrip: UUID? { if case .trip(let id) = self { id } else { nil } }
}
