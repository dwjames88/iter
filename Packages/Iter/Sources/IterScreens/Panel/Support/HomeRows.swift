import SwiftUI
import IterFeatures
import IterModel
import IterUI

extension ScoreChip {
    /// A chip of any size from the values a row carries (`PlaceRowView.Chip` builds only the regular one, inside the kit).
    init(_ c: PlaceRowView.Chip, size: ScoreChip.Size) {
        self.init(kind: c.kind, time: c.time, zone: c.zone, score: c.score, size: size, state: c.state, band: c.band, confidence: c.confidence,
                  dayWord: c.caption?.dayWord, zoneIsEstimate: c.caption?.zoneIsEstimate ?? false)
    }
}

/// A folder in Home's Trips or Saved Places on the iPhone: the same row as a trip (36 circle, name, one line under it) with a folder symbol
/// and a chevron. `TripRowView` draws the route symbol only, so a folder is this view, built to the same measures.
struct FolderRowView: View {
    var name: String
    /// "Folder · 1 trip".
    var detail: String
    var action: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .headline) private var circle: CGFloat = 36

    var body: some View {
        Button(action: action) {
            HStack(spacing: 0) {
                Image(systemName: "folder").font(IterFont.subheadline).foregroundStyle(IterText.primary)
                    .frame(width: circle, height: circle).background(.fill.tertiary, in: .circle)
                    .padding(.trailing, 12).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(IterFont.headline).foregroundStyle(IterText.primary).lineLimit(typeSize >= .accessibility1 ? 3 : 1)
                    Text(detail).font(IterFont.subheadline).foregroundStyle(IterText.secondary).lineLimit(typeSize >= .accessibility1 ? 3 : 1)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(IterFont.subheadline.weight(.semibold)).foregroundStyle(IterText.tertiary).accessibilityHidden(true)
            }
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: TripRowView.minHeight(style: .phone), alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(detail)")
        .accessibilityAddTraits(.isButton)
    }
}

/// A saved place in the sidebar list (DESIGN 2.1, Mac and iPad): two lines, its name over its window ("Sunrise 7:24 AM tomorrow"), and the
/// compact chip trailing, 40 high. The compact chip has no time, so the line states the window, the time and the day.
struct SidebarPlaceLine: View {
    var name: String
    var line: String?
    var chip: PlaceRowView.Chip?
    var action: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(name).font(IterFont.body).foregroundStyle(IterText.primary).lineLimit(1).truncationMode(.tail)
                    if let line { Text(line).font(IterFont.subheadline).foregroundStyle(IterText.secondary).lineLimit(typeSize >= .accessibility1 ? 3 : 1) }
                }
                Spacer(minLength: 4)
                if let chip { ScoreChip(chip, size: .compact) }
            }
            .padding(.vertical, 2)
            .frame(maxWidth: .infinity, minHeight: IterGrid.sidebarRowDouble, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([name, line].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(.isButton)
    }
}

/// A recent search: a clock symbol, the query or place name in `body`, and "2 places · today" in `footnote`. 48 high in the sheet, with the
/// symbol in a 36 pt circle; in the Mac and iPad sidebar a single line 28 high with the bare symbol (DESIGN 2.1).
struct RecentRow: View {
    var title: String
    var detail: String?
    var action: () -> Void

    @Environment(\.panelPresentation) private var presentation
    @ScaledMetric(relativeTo: .body) private var symbol: CGFloat = 36

    var body: some View {
        let sheet = presentation == .sheet
        Button(action: action) {
            HStack(spacing: sheet ? 12 : 8) {
                Image(systemName: "clock").font(IterFont.subheadline).foregroundStyle(IterText.secondary).accessibilityHidden(true)
                    .frame(width: sheet ? symbol : 16, height: sheet ? symbol : 16).background(sheet ? AnyShapeStyle(.fill.tertiary) : AnyShapeStyle(.clear), in: .circle)
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(IterFont.body).foregroundStyle(IterText.primary).lineLimit(1).truncationMode(.tail)
                    if sheet, let detail { Text(detail).font(IterFont.footnote).foregroundStyle(IterText.secondary).lineLimit(1) }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, sheet ? 6 : 0)
            .frame(maxWidth: .infinity, minHeight: sheet ? 48 : IterGrid.sidebarRowSingle, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([title, detail].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(.isButton)
    }
}

/// The category chips of Home: one per feature kind the search understands, a symbol and a word in `subheadline` medium, 36 high in a
/// 44 high scroll row, 8 apart (DESIGN 2.1).
struct CategoryChips: View {
    /// The kinds, in the spec's order.
    static let kinds: [FeatureKind] = [.viewpoint, .arch, .lake, .waterfall, .peak, .beach, .canyon, .lighthouse]

    /// The word a chip shows and fills the field with. `FeatureKind.pluralName` says "mountains" for a peak; the chip says "Peaks".
    static func word(_ kind: FeatureKind) -> String { kind == .peak ? "Peaks" : kind.pluralName.capitalized }

    var onChoose: (FeatureKind) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Self.kinds, id: \.self) { kind in
                    Button { onChoose(kind) } label: {
                        Label { Text(Self.word(kind)) } icon: { CategorySymbolImage(CategorySymbol.symbol(kind)) }
                            .font(IterFont.subheadline.weight(.medium))
                            .foregroundStyle(IterText.primary)
                            .labelStyle(.titleAndIcon)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 36)
                            .background(.fill.tertiary, in: .capsule)
                            .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .frame(minHeight: PanelMetrics.target)
                    .accessibilityLabel(String(localized: "Search \(Self.word(kind).lowercased())"))
                }
            }
            .padding(.horizontal, PanelMetrics.margin)
        }
        .scrollClipDisabled()
        .frame(minHeight: 44)
    }
}
