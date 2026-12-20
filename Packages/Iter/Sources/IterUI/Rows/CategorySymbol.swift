import IterModel
import SwiftUI

/// One symbol per kind of place (DESIGN 2.1 "Category symbols"), none shared with a light window (`sun.haze`, `sunrise`,
/// `sunset`, `moon.haze`, `moon.stars`) or a status. A place row shows its `FeatureKind` symbol when it has one, else its
/// `PlaceCategory` symbol. Five are custom template symbols in this package's asset catalogue (`iter.arch`, `iter.butte`,
/// `iter.canyon`, `iter.cave`, `iter.bridge`), drawn on the SF Symbols grid.
public enum CategorySymbol: Sendable, Hashable {
    case system(String)
    case custom(String)

    public var name: String {
        switch self {
        case .system(let n), .custom(let n): n
        }
    }

    public static let customNames = ["iter.arch", "iter.butte", "iter.canyon", "iter.cave", "iter.bridge"]

    public static func symbol(_ feature: FeatureKind) -> CategorySymbol {
        switch feature {
        case .viewpoint: .system("binoculars")
        case .arch: .custom("iter.arch")
        case .peak: .system("mountain.2")
        case .lake: .system("water.waves")
        case .waterfall: .system("drop")
        case .beach: .system("beach.umbrella")
        case .canyon: .custom("iter.canyon")
        case .lighthouse: .system("light.beacon.max")
        case .glacier: .system("snowflake")
        case .hotSpring: .system("flame")
        case .cave: .custom("iter.cave")
        case .bridge: .custom("iter.bridge")
        case .castle: .system("building.columns")
        }
    }

    public static func symbol(_ category: PlaceCategory) -> CategorySymbol {
        switch category {
        case .landscape: .system("mountain.2")
        case .desert: .custom("iter.butte")
        case .coast: .system("water.waves")
        case .waterfall: .system("drop")
        case .forest: .system("tree")
        case .urban: .system("building.2")
        case .architecture: .system("building.columns")
        case .street: .system("figure.walk")
        case .wildlife: .system("pawprint")
        case .astro: .system("star")
        }
    }

    /// The feature's symbol when the place has one, else its category's.
    public static func symbol(feature: FeatureKind?, category: PlaceCategory) -> CategorySymbol {
        feature.map(symbol) ?? symbol(category)
    }
}

/// A category symbol as an `Image`; the font sets its size, like any SF Symbol.
public struct CategorySymbolImage: View {
    public let symbol: CategorySymbol

    public init(_ symbol: CategorySymbol) { self.symbol = symbol }

    public var body: some View {
        switch symbol {
        case .system(let name): Image(systemName: name)
        case .custom(let name): Image(name, bundle: .module)
        }
    }
}
