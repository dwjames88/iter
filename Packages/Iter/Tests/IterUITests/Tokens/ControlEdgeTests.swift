import Foundation
import SwiftUI
import Testing

@testable import IterUI

/// `control/edge` is the boundary of a control where its fill alone does not mark it (a text field's box). It takes the values of `route/inactive`
/// in every appearance and contrast setting that token defines, so no new colour exists.
@Suite("Control edge token") struct ControlEdgeTests {
    @Test func resolvesAndEqualsRouteInactiveInLightAndDark() {
        let edge = TokenValues.color("control/edge"), route = TokenValues.color("route/inactive")
        #expect(edge.light == "#9C7B70" && edge.dark == "#8F6E62")
        #expect(edge.light == route.light && edge.dark == route.dark)
        // route/inactive has no Increase Contrast pair, so neither has this: every setting resolves to the same value as the route's.
        #expect(edge.highContrast == nil && route.highContrast == nil)
        for dark in [false, true] {
            for increased in [false, true] {
                #expect(edge.rgb(dark: dark, increasedContrast: increased) == route.rgb(dark: dark, increasedContrast: increased))
            }
        }
    }

    @Test func theColourAccessorResolvesInTheEnvironmentLikeTheRoutes() {
        var light = EnvironmentValues(), dark = EnvironmentValues()
        light.colorScheme = .light
        dark.colorScheme = .dark
        for env in [light, dark] {
            #expect(IterColor.resolve("control/edge", in: env) == IterColor.resolve("route/inactive", in: env))
        }
        _ = IterColor.controlEdge
    }
}
