import SwiftUI
import Testing
@testable import IterScreens

/// The Trips header's capsule (Home's New Trip) at accessibility type sizes: from accessibility1 it has a row of its own under the title row
/// (the iPhone sheet at accessibility3 broke "Trips" inside its word when the capsule shared the row). The rule is `PanelSectionHeader.stacks`;
/// the picture is `k1HomeAccessibility3`. A hosted view measures the laid-out height on the Mac, where the fonts do not scale with the
/// type size, so what is asserted here is the structure (a row of its own, or not), and the broken word is the reference's to show.
@MainActor @Suite struct PanelSectionHeaderTests {
    @Test func theCapsuleHasARowOfItsOwnFromTheFirstAccessibilitySize() {
        for size in DynamicTypeSize.allCases {
            #expect(PanelSectionHeader.stacks(at: size) == (size >= .accessibility1), "\(size)")
        }
    }

    #if os(macOS)
    private func height(capsule: Bool, trailing: Bool = true, _ size: DynamicTypeSize) -> CGFloat {
        let header = PanelSectionHeader(title: "Trips", trailing: trailing ? "See All" : nil, capsule: capsule ? .init(title: "New Trip", systemImage: "plus", perform: {}) : nil)
            .environment(\.dynamicTypeSize, size)
        return NSHostingController(rootView: header).sizeThatFits(in: CGSize(width: 370, height: 2000)).height
    }

    private func chipHeight(_ size: DynamicTypeSize) -> CGFloat {
        let chip = Button {} label: { Label("New Trip", systemImage: "plus") }.buttonStyle(PanelChipStyle()).environment(\.dynamicTypeSize, size)
        return NSHostingController(rootView: chip).sizeThatFits(in: CGSize(width: 370, height: 2000)).height
    }

    @Test func atAccessibilitySizeTheHeaderIsTheTitleRowPlusTheCapsulesRow() {
        let size = DynamicTypeSize.accessibility3
        let plain = height(capsule: false, size), with = height(capsule: true, size)
        #expect(abs(with - (plain + 4 + chipHeight(size))) < 1, "title row \(plain) + 4 + chip \(chipHeight(size)) = \(plain + 4 + chipHeight(size)); the header is \(with)")
    }

    @Test func atOrdinarySizesTheCapsuleSharesTheTitlesRow() {
        for size in [DynamicTypeSize.large, .xxxLarge] {
            let plain = height(capsule: false, size), with = height(capsule: true, size)
            #expect(with < plain + 4 + chipHeight(size) - 1, "\(size): the capsule stays on the title's row: \(with) against \(plain) + 4 + \(chipHeight(size))")
        }
    }
    #endif
}
