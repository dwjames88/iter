/// The fields of a stay that are private to the person who booked it: a shared trip file leaves them out and names them in its
/// `withheld` list, and Siri never speaks them. One list for both, so a field added here is withheld by both.
/// The raw value is the field's key in a stop's `costs` in an `.iter` file, which is the file format's contract.
public enum PrivateStayField: String, CaseIterable, Hashable, Sendable {
    case bookingLink = "stayURL"
    case confirmation = "stayConfirmation"
    case notes = "stayNotes"

    /// Its name in a shared trip file's `withheld` list.
    public var withheldName: String { "stop.costs." + rawValue }
}
