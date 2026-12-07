import SwiftUI

#Preview("Place and trip rows") {
    VStack(alignment: .leading, spacing: 0) {
        PlaceRowView(name: "Mesa Arch", figure: .init(seconds: 38 * 60, meters: 44_800, isRouted: true), detail: .init("Canyonlands National Park, UT"),
                     symbol: CategorySymbol.custom("iter.butte"), chip: PreviewSamples.mesaChip, style: .phone)
        TripRowView(name: "Canyon Country", detail: "Dec 8 – 11 · 9 stops", trailing: "tomorrow", style: .phone)
        PlaceRowView(name: "Mesa Arch", figure: .init(seconds: 38 * 60, meters: 44_800, isRouted: true), detail: .init("Arch · 1 source", isSaved: true),
                     symbol: CategorySymbol.system("mountain.2"), chip: PreviewSamples.mesaChip, style: .sidebar)
    }
    .padding()
}
