import Testing
import IterModel

/// The private stay fields and their names in a trip file: the keys are the file format's contract and never change once shipped.
@Suite struct PrivateStayFieldTests {
    @Test func theThreeFieldsAndTheirNames() {
        #expect(PrivateStayField.allCases == [.bookingLink, .confirmation, .notes])
        #expect(PrivateStayField.allCases.map(\.rawValue) == ["stayURL", "stayConfirmation", "stayNotes"])
        #expect(PrivateStayField.allCases.map(\.withheldName)
                    == ["stop.costs.stayURL", "stop.costs.stayConfirmation", "stop.costs.stayNotes"])
        #expect(PrivateStayField(rawValue: "stayTotalCents") == nil && PrivateStayField(rawValue: "stayMapItemID") == nil)
    }
}
