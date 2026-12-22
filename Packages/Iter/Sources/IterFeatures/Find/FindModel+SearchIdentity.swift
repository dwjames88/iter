import Foundation

extension FindModel {
    /// Which search the results on screen belong to: a new number each time a query starts (a discovery, a place lookup, Search Here, a
    /// quick choice) and when one is cancelled or cleared, and the same number for everything that one query delivers, its results arriving
    /// one at a time included. The shells give it to the map session with each framing request (`MapSession.searchSubmitted(search:)`),
    /// so the camera frames a new query's results whatever they contain, and does not frame the same query's results again.
    public var searchIdentity: Int { runGeneration }
}
