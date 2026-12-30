import SwiftUI
import FuelLogShared

/// How a milestone reads, and the look of its stamp. Everything that is shared
/// as a picture goes through here, and none of it names a place.
struct MilestoneWording {
    let milestone: Milestone
    let vehicle: Vehicle

    private var unit: OdometerUnit { vehicle.odometerUnit }
    private func distance(_ value: Double) -> String { unit.text(for: value) }
    private func number(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0))) }
    private func money(_ value: Double) -> String { value.formatted(.currency(code: vehicle.currencyRaw)) }
    /// "62.8 MPG": which country's gallon is known to whoever drives the car.
    private var economy: String {
        let unit = vehicle.efficiencyUnit.displayName.replacing(/\s*\(.*\)/, with: "")
        return "\(milestone.value.formatted(.number.precision(.fractionLength(1)))) \(unit)"
    }
    private var isElectric: Bool { vehicle.efficiencyUnit.energyKind == .electricity }
    /// "1 year", "5 years", in the form the language asks for.
    private var years: String {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .full
        return formatter.string(from: DateComponents(year: Int(milestone.value))) ?? number(milestone.value)
    }

    var title: String {
        if milestone.isSurprise { return String(localized: "Surprise") }
        switch milestone.kind {
        case .logged: return distance(milestone.value)
        case .odometer: return milestone.value == 100_000 ? String(localized: "Six Figures") : distance(milestone.value)
        case .bestTank: return isElectric ? String(localized: "Best Charge") : String(localized: "Best Tank")
        case .firstChargeAway: return String(localized: "First Charge Away")
        case .fullYear: return String(localized: "A Full Year")
        case .onTime: return String(localized: "Right on Time")
        case .aroundTheEarth: return String(localized: "Around the Earth")
        case .manyStations, .stations: return String(localized: "\(Int(milestone.value)) Stations")
        case .firstStamp: return String(localized: "First Stamp")
        case .firstTrip: return String(localized: "First Trip")
        case .bestPrice: return String(localized: "Best Price")
        case .coastToCoast: return String(localized: "Coast to Coast")
        case .firstOilChange: return vehicle.fuelType.hasEngineOil ? String(localized: "First Oil Change") : String(localized: "First Service")
        case .birthday: return String(localized: "Happy Birthday")
        case .longestTank: return isElectric ? String(localized: "Longest Charge") : String(localized: "Longest Tank")
        case .regular: return String(localized: "The Regular")
        case .onBudget: return String(localized: "On Budget")
        case .energy: return FuelUnit.kwh.text(for: milestone.value, digits: 0...0)
        case .toTheMoon: return String(localized: "To the Moon")
        case .luckyNumber: return String(localized: "Lucky Number")
        case .onTheDot: return String(localized: "On the Dot")
        }
    }

    /// One line on what it takes, or took.
    var detail: String {
        if milestone.isSurprise { return String(localized: "Keep logging and it will show itself.") }
        switch milestone.kind {
        case .logged: return String(localized: "Logged with Fuel Log")
        case .odometer: return milestone.value == 100_000 ? String(localized: "\(distance(milestone.value)) on the odometer") : String(localized: "On the odometer")
        case .bestTank: return isElectric ? String(localized: "The most economical charge so far") : String(localized: "The most economical tank so far")
        case .firstChargeAway: return String(localized: "The first charge at a public charger")
        case .fullYear: return String(localized: "Something logged every month for a year")
        case .onTime: return String(localized: "Five services in a row, all on time")
        case .aroundTheEarth: return String(localized: "\(distance(milestone.value)) logged, once around the equator")
        case .manyStations, .stations: return String(localized: "Stops at \(Int(milestone.value)) different stations")
        case .firstStamp: return String(localized: "The first log for this vehicle")
        case .firstTrip: return String(localized: "The first trip logged")
        case .bestPrice: return String(localized: "The lowest price paid so far")
        case .coastToCoast: return String(localized: "Two stops \(distance(milestone.value)) apart")
        case .firstOilChange: return String(localized: "The first one logged")
        case .birthday:
            if milestone.needsSetup { return String(localized: "Add the purchase date to the vehicle to count its years.") }
            return String(localized: "\(years) since it was bought")
        case .longestTank: return isElectric ? String(localized: "The farthest between two charges") : String(localized: "The farthest between two full tanks")
        case .regular: return String(localized: "25 visits to the same station")
        case .onBudget:
            return milestone.needsSetup ? String(localized: "Set a monthly budget in Settings to start.") : String(localized: "Six months in a row within the budget")
        case .energy: return String(localized: "Charged and logged")
        case .toTheMoon: return String(localized: "\(distance(milestone.value)) logged, the way to the Moon")
        case .luckyNumber: return String(localized: "The odometer read \(number(milestone.value))")
        case .onTheDot: return String(localized: "A stop that came to exactly \(money(milestone.value))")
        }
    }

    /// "31 of 50", while it isn't reached; nil when a count says nothing.
    var progress: String? {
        guard !milestone.isReached, !milestone.isSurprise, !milestone.needsSetup, milestone.goal > 1 else { return nil }
        return String(localized: "\(number(milestone.current.rounded(.down))) of \(number(milestone.goal))")
    }

    /// "19 to go".
    var remaining: String? {
        guard progress != nil else { return nil }
        return String(localized: "\(number(milestone.remaining.rounded(.up))) to go")
    }

    // MARK: The stamp

    struct Stamp {
        enum Outline { case circle, box, oval, hexagon }
        enum Ink { case blue, red, green, purple, brown }
        let outline: Outline
        let ink: Ink
        let icon: String
        /// Degrees. Real stamps are never straight.
        let angle: Double
        let top: String
        let middle: String
        let bottom: String?
    }

    var stamp: Stamp {
        func stamp(_ outline: Stamp.Outline, _ ink: Stamp.Ink, _ icon: String, _ angle: Double, _ top: String, _ middle: String) -> Stamp {
            let date = milestone.reached?.date.formatted(.dateTime.day(.twoDigits).month(.abbreviated).year())
            return Stamp(outline: outline, ink: ink, icon: icon, angle: milestone.isReached ? angle : 0,
                         top: progress ?? top, middle: middle, bottom: date ?? remaining)
        }
        if milestone.isSurprise {
            return stamp(milestone.kind == .luckyNumber ? .circle : .box, .blue, "questionmark", 0, String(localized: "Hidden"), String(localized: "Surprise"))
        }
        let logged = String(localized: "Logged"), first = String(localized: "First")
        switch milestone.kind {
        case .logged: return stamp(.circle, .blue, "flag.checkered", -11, logged, distance(milestone.value))
        case .odometer:
            let odometer = String(localized: "Odometer"), reading = number(milestone.value)
            // Three goals share the kind; the pages place them apart.
            if milestone.value == 100_000 { return stamp(.hexagon, .red, "car.fill", 8, odometer, reading) }
            return milestone.value < 100_000 ? stamp(.circle, .blue, "car.fill", 9, odometer, reading) : stamp(.box, .purple, "car.fill", -5, odometer, reading)
        case .bestTank: return stamp(.box, .green, "leaf.fill", 5, title, milestone.isReached ? economy : title)
        case .firstChargeAway: return stamp(.oval, .purple, "bolt.car.fill", -7, String(localized: "Away from Home"), String(localized: "First Charge"))
        case .fullYear: return stamp(.oval, .blue, "calendar", -5, String(localized: "12 Months"), String(localized: "Full Year"))
        case .onTime: return stamp(.circle, .brown, "wrench.and.screwdriver.fill", 12, String(localized: "5 in a Row"), String(localized: "On Time"))
        case .aroundTheEarth: return stamp(.circle, .green, "globe.americas.fill", -8, distance(milestone.value), String(localized: "Around the Earth"))
        case .manyStations: return stamp(.box, .red, "mappin.and.ellipse", 6, String(localized: "Stopped At"), title)
        case .firstStamp: return stamp(.box, .red, "book.closed.fill", -6, String(localized: "Where It Began"), title)
        case .stations: return stamp(.hexagon, .purple, "mappin.and.ellipse", 6, String(localized: "Stopped At"), title)
        case .bestPrice:
            return stamp(.oval, .green, "tag.fill", -6, title, milestone.isReached ? "\(money(milestone.value)) / \(vehicle.fuelUnit.abbreviation)" : title)
        case .firstTrip: return stamp(.oval, .brown, "suitcase.fill", -9, logged, title)
        case .firstOilChange:
            return vehicle.fuelType.hasEngineOil ? stamp(.box, .blue, "drop.fill", 6, first, String(localized: "Oil Change")) : stamp(.box, .blue, "wrench.adjustable.fill", 6, first, String(localized: "Service"))
        case .coastToCoast: return stamp(.oval, .red, "road.lanes", 7, distance(milestone.value), title)
        case .birthday: return stamp(.circle, .purple, "birthday.cake.fill", -10, years, String(localized: "Birthday"))
        case .longestTank: return stamp(.oval, .green, "arrow.up.right", -7, title, milestone.isReached ? distance(milestone.value) : title)
        case .regular: return stamp(.box, .brown, "star.fill", 7, title, String(localized: "25 Visits"))
        case .onBudget: return stamp(.circle, .green, "banknote.fill", 9, String(localized: "6 Months"), title)
        case .energy: return stamp(.hexagon, .purple, "bolt.fill", -6, String(localized: "Charged"), title)
        case .toTheMoon: return stamp(.circle, .blue, "moon.fill", 10, distance(milestone.value), title)
        case .luckyNumber: return stamp(.circle, .red, "sparkles", -9, title, number(milestone.value))
        case .onTheDot: return stamp(.box, .brown, "target", 6, title, money(milestone.value))
        }
    }

    /// For VoiceOver: what is on the stamp, as a sentence would say it.
    var accessibilityValue: String {
        if let reached = milestone.reached { return String(localized: "Reached \(reached.date.formatted(date: .long, time: .omitted))") }
        return [String(localized: "Not reached yet"), progress].compactMap { $0 }.joined(separator: ", ")
    }
}
