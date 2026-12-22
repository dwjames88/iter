import IterCosts

extension CostsWords {
    /// The words of the Garage and the vehicle sheet that no other package uses (DESIGN 2.14, 2.8, 9, frame 18). `GarageView` and
    /// `VehicleSheet` take every word from here, from `CostsWords`, or from the models, and neither they nor the models hold a literal of
    /// their own. Nested so that no sibling package's extension of `CostsWords` can collide with them. Each is DESIGN's unless it says "ours".
    public enum Garage {
        /// The screen: a section of Settings on iOS and a pane of Settings on the Mac (2.14, section 8), never a level of a trip's stack.
        public static let title = "Garage"
        /// The form's toggle, and the spoken label of the checkmark on the default vehicle's row (2.14).
        public static let defaultVehicle = "Default vehicle"
        /// A row's swipe action and Control-click item (2.14: "delete by swipe or Control-click"). Its undo name is `deleteVehicle`.
        public static let delete = "Delete"
        /// The visible button on each row of the trip's vehicle chooser that opens the vehicle's form (2.12); a tap on the row chooses it.
        public static let edit = "Edit"
        /// The Edit button as it is spoken, with the vehicle it opens: "Edit 2023 Toyota Camry LE/SE".
        public static func editSpoken(_ vehicleName: String) -> String { "\(edit) \(vehicleName)" }
        /// The foot's second line, after the credit (frame 18: "EPA file of Nov 20, 2026."), the date in 6.1's Date form (2.14, R11-4).
        public static func epaFileOf(_ date: String) -> String { "EPA file of \(date)." }

        /// The sheet's title, picker and form alike, adding or editing (2.8's "Vehicle" sheet; frame 18).
        public static let sheetTitle = "Vehicle"
        /// Ours: the leading button of a pushed form, which asks "Discard Changes?" when something was changed. The house has no
        /// reachable constant ("Back" is written in place in `PanelChrome` and `FindPlaceCard`).
        public static let back = "Back"
        /// Ours: a Garage row's iOS hint, in the house's hint form ("Shows what moved the score", `PlaceModules`).
        public static let opensVehicle = "Opens the vehicle"
        // The sheet's buttons (2.8): Cancel leading (`CostsWords.cancel`, shared); Next on the picker, then Add, or Save when editing.
        public static let next = "Next"
        public static let add = "Add"
        public static let save = "Save"

        // The picker's four levels (2.14), each also its list's spoken prefix, "Year, 2023" (9).
        public static let year = "Year"
        public static let make = "Make"
        public static let model = "Model"
        public static let trim = "Trim"

        // The form's rows (2.14). Fuel grade is `CostsWords.fuelGrade` (Trip Settings has the row too); Highway and Combined are
        // `FuelBasis`'s titles: one word per thing.
        public static let name = "Name"
        public static let kind = "Kind"
        public static let city = "City"
        public static let kWhPer100Miles = "kWh per 100 mi"
        public static let range = "Range"
        public static let tank = "Tank"
        /// The Tank field's prompt (2.14: "Tank (optional)"; frame 18).
        public static let optional = "Optional"
        /// The section holding the figures (frame 18), and its footer while they come from the EPA's row.
        public static let fuelEconomy = "Fuel economy"
        public static let fromEPA = "From the EPA data. A figure you change shows Reset."
        /// Beside "EPA 32" (2.14).
        public static let reset = "Reset"
        /// "EPA 32" under a figure that differs from the catalogue's (2.14).
        public static func epaFigure(_ figure: String) -> String { "EPA \(figure)" }

        // Ours: the unit after a figure field, as 6.1 writes the figures ("32 mpg", "272 mi", "13.2 gal").
        public static let mpg = "mpg"
        public static let miles = "mi"
        public static let gallons = "gal"

        /// The Kind row's choices (2.14).
        public static func kindName(_ kind: Vehicle.Kind) -> String {
            switch kind {
            case .gas: "Gas"
            case .diesel: "Diesel"
            case .hybrid: "Hybrid"
            case .plugInHybrid: "Plug-in Hybrid"
            case .electric: "Electric"
            }
        }

        // Ours: the units in words, as `CostsWords.spokenEnergy` says them, for VoiceOver (9): a row's figures and each figure field's.
        public static let spokenMilesPerGallon = "miles per gallon"
        public static let spokenKWhPer100Miles = "kilowatt hours per 100 miles"
        public static let spokenMiles = "miles"
        public static let spokenGallons = "gallons"

        // A vehicle's figures in its row and a trim's (2.14), "28 city", "272 mi range", and spoken: "32 miles per gallon",
        // "25.5 kilowatt hours per 100 miles", "272 miles range".
        static func cityFigure(_ mpg: String) -> String { "\(mpg) city" }
        static func rangeFigure(_ miles: String) -> String { "\(miles) mi range" }
        static func spokenMPG(_ figure: String) -> String { "\(figure) \(spokenMilesPerGallon)" }
        static func spokenKWh(_ figure: String) -> String { "\(figure) \(spokenKWhPer100Miles)" }
        static func spokenRange(_ miles: String) -> String { "\(miles) \(spokenMiles) range" }

        /// Ours: the refusal under a figure field, for a figure out of its bounds, unreadable, or with a decimal too
        /// many, shaped as 4.6's "Enter a price from $0.500 to $20.000".
        static func refusal(_ field: VehicleFormModel.Field, from: String, to: String) -> String {
            switch field {
            case .city, .highway, .combined: "Enter mpg from \(from) to \(to)"
            case .kWhPer100Miles: "Enter kWh/100 mi from \(from) to \(to)"
            case .rangeMiles: "Enter a range from \(from) to \(to) mi"
            case .tankGallons: "Enter a tank size from \(from) to \(to) gal"
            }
        }
    }
}
