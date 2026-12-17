// xcode: set sdk=iOS

//
//  AppIntents.swift
//  Fuel Log
//
//  Created by Denis Yeremuk on 3/12/26.
//
//  Siri, Shortcuts and Apple Intelligence surface. Vehicles are app entities
//  (indexed in Spotlight so Siri can find "my Prius" however it's described),
//  and the intents cover logging (fuel, charge, service), questions (spend,
//  economy, last fill-up, status) and opening a vehicle.
//
//  Type names, entity ids, enum raw values and shortcut phrases are a public
//  contract with saved shortcuts - add to them, don't rename.
//

import SwiftUI
import CoreData
import CoreSpotlight
import CoreTransferable
import AppIntents
import FuelLogShared

// MARK: - Vehicle Entity (for Siri / Shortcuts / Spotlight)

struct VehicleEntity: AppEntity, IndexedEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Vehicle")
    static let defaultQuery = VehicleQuery()
    /// NSUserActivity type the dashboard publishes for the vehicle on screen.
    static let viewActivityType = "com.motosung.fuellog.viewVehicle"

    let id: UUID
    @Property(title: "Name") var name: String
    @Property(title: "Make") var make: String
    @Property(title: "Model") var model: String
    @Property(title: "Year") var year: Int?
    @Property(title: "Fuel Type") var fuelType: String
    @Property(title: "Odometer") var odometer: Double?

    init(vehicle: Vehicle) {
        id = vehicle.id
        name = vehicle.name
        make = vehicle.make
        model = vehicle.model
        year = vehicle.year
        fuelType = vehicle.fuelType.displayName
        odometer = vehicle.lastOdometer
        isElectric = vehicle.fuelType == .electric
    }

    private var isElectric = false

    /// "2024 Toyota Prius Prime", or whatever parts are filled in.
    var subtitle: String {
        [year.map(String.init), make, model].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(name)",
            subtitle: subtitle.isEmpty ? nil : "\(subtitle)",
            image: .init(systemName: isElectric ? "bolt.car.fill" : "car.fill")
        )
    }

    var attributeSet: CSSearchableItemAttributeSet {
        let attributes = CSSearchableItemAttributeSet(contentType: .content)
        attributes.title = name
        attributes.displayName = name
        attributes.contentDescription = subtitle
        attributes.keywords = [make, model, fuelType].filter { !$0.isEmpty }
        return attributes
    }
}

/// Lets Siri pass a vehicle to another app (a message, a note) as text.
extension VehicleEntity: Transferable {
    static var transferRepresentation: some TransferRepresentation {
        ProxyRepresentation(exporting: \.transferSummary)
    }

    var transferSummary: String { subtitle.isEmpty ? name : "\(name) (\(subtitle))" }
}

struct VehicleQuery: EntityStringQuery {
    @MainActor
    private func openContext() throws -> NSManagedObjectContext {
        try FuelLogContainer.viewContext()
    }

    @MainActor
    private func activeVehicles() throws -> [Vehicle] {
        try openContext().fetch(Vehicle.self)
            .filter { !$0.isArchived }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    @MainActor
    func entities(for identifiers: [VehicleEntity.ID]) async throws -> [VehicleEntity] {
        try activeVehicles().filter { identifiers.contains($0.id) }.map(VehicleEntity.init)
    }

    /// Siri passes what the person said ("my Prius", "the truck"); match on
    /// any of the name, make or model.
    @MainActor
    func entities(matching string: String) async throws -> [VehicleEntity] {
        let needle = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return try await suggestedEntities() }
        return try activeVehicles().filter { vehicle in
            [vehicle.name, vehicle.make, vehicle.model, "\(vehicle.make) \(vehicle.model)"]
                .contains { $0.localizedCaseInsensitiveContains(needle) }
        }.map(VehicleEntity.init)
    }

    @MainActor
    func suggestedEntities() async throws -> [VehicleEntity] {
        try activeVehicles().map(VehicleEntity.init)
    }
}

@available(iOS 27.0, *)
extension VehicleQuery: IndexedEntityQuery {
    func reindexEntities(for identifiers: [VehicleEntity.ID], indexDescription: CSSearchableIndexDescription) async throws {
        try await CSSearchableIndex.default().indexAppEntities(entities(for: identifiers))
    }

    func reindexAllEntities(indexDescription: CSSearchableIndexDescription) async throws {
        try await CSSearchableIndex.default().indexAppEntities(suggestedEntities())
    }
}

/// Keeps Spotlight's copy of the garage current. Apple Intelligence finds
/// vehicles through Spotlight's semantic index, so this runs at launch and
/// whenever a vehicle changes (see ContentView).
enum VehicleSpotlightIndexer {
    @MainActor
    static func reindex(_ vehicles: [Vehicle]) async {
        let entities = vehicles.filter { !$0.isArchived }.map(VehicleEntity.init)
        let index = CSSearchableIndex.default()
        try? await index.deleteAppEntities(ofType: VehicleEntity.self)
        guard !entities.isEmpty else { return }
        try? await index.indexAppEntities(entities)
    }
}

// MARK: - Errors

enum FuelLogIntentError: Swift.Error, CustomLocalizedStringResourceConvertible {
    case noVehicle
    case missingVolume
    case missingPrice
    case missingEnergy
    case serviceLoggingOff
    case vehicleCannotCharge(String)
    case assistantUnavailable
    case noChargingSession

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .noVehicle: return "No active vehicle found. Please add a vehicle first."
        case .missingVolume: return "Please provide the fuel volume."
        case .missingPrice: return "Please provide the price per unit."
        case .missingEnergy: return "Please provide the energy added, in kWh."
        case .serviceLoggingOff: return "Service logging is turned off in Fuel Log's settings."
        case .vehicleCannotCharge(let name): return "\(name) isn't a plug-in vehicle, so a charge can't be logged for it."
        case .assistantUnavailable: return "Ask Fuel Log needs Foundation Intelligence, which isn't available on this device."
        case .noChargingSession: return "No charging session is running."
        }
    }
}

// MARK: - Shared helpers

@MainActor
func openContext() throws -> NSManagedObjectContext {
    try FuelLogContainer.viewContext()
}

/// The vehicle an intent should act on: the one named, else the one shown on
/// the dashboard, else the first in the garage. `preferPlugIn` steers a
/// charge logged with no vehicle named to something that can actually charge.
@MainActor
func resolveVehicle(_ entity: VehicleEntity?, in context: NSManagedObjectContext, preferPlugIn: Bool = false) throws -> Vehicle {
    let unarchived = try context.fetch(Vehicle.self).filter { !$0.isArchived }
    if let id = entity?.id, let match = unarchived.first(where: { $0.id == id }) { return match }
    let selectedID = UUID(uuidString: UserDefaults.standard.string(forKey: "lastSelectedVehicleID") ?? "")
    if preferPlugIn {
        let plugIns = unarchived.filter { $0.fuelType == .electric || $0.fuelType == .plugInHybrid }
        if let selected = plugIns.first(where: { $0.id == selectedID }) { return selected }
        if let first = plugIns.first { return first }
    }
    if let selected = unarchived.first(where: { $0.id == selectedID }) { return selected }
    if let first = unarchived.first { return first }
    throw FuelLogIntentError.noVehicle
}

@MainActor
private func resolveLocation(named name: String?, for vehicle: Vehicle, in context: NSManagedObjectContext) throws -> GasLocation? {
    guard let rawName = name, !rawName.isEmpty else { return nil }
    let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }

    // Only stations in the vehicle's share zone; see FamilySharing.
    let locations = FamilySharing.shared.compatibleLocations(for: vehicle, from: try context.fetch(GasLocation.self))
    if let existing = locations.first(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
        return existing
    }

    let newLocation = GasLocation(name: trimmed, latitude: 0, longitude: 0)
    context.insert(newLocation, alongside: vehicle)
    return newLocation
}

/// Save, then the same follow-ups the in-app forms run: smart reminders and
/// the widget snapshot (logging from Siri must not leave widgets stale).
@MainActor
func finishLogging(for vehicle: Vehicle, in context: NSManagedObjectContext) throws {
    try context.save()
    if UserDefaults.standard.bool(forKey: "smartRemindersEnabled") {
        SmartRemindersManager.shared.updateReminders(for: vehicle)
    }
    WidgetSnapshotUpdater.update(from: context, lastSelectedVehicleID: UserDefaults.standard.string(forKey: "lastSelectedVehicleID") ?? "")
}

// MARK: - Logging intents

struct LogFuelIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Fuel"
    static let description = IntentDescription("Logs a fuel fill-up (gas or diesel) for one of your vehicles: the volume, the price per gallon or liter, and optionally the odometer and station. For an EV charge that already happened, use Log Charge instead.", searchKeywords: ["gas", "petrol", "diesel", "fill up", "refuel", "pump"])

    @Parameter(title: "Vehicle", description: "The vehicle to use. Leave empty for the vehicle shown on the dashboard.")
    var vehicle: VehicleEntity?

    @Parameter(title: "Volume", description: "Amount of fuel added, in the vehicle's unit (gallons or liters).")
    var volume: Double

    @Parameter(title: "Price per Unit", description: "Price paid per gallon or liter, in the vehicle's currency, such as 3.49.")
    var pricePerUnit: Double

    @Parameter(title: "Odometer", description: "Odometer reading at the time, in the vehicle's distance unit.")
    var odometer: Double?

    @Parameter(title: "Location", description: "Name of the station or place, such as Costco or Shell on Main Street. A saved station with the same name is reused.")
    var location: String?

    @Parameter(title: "Date", description: "When it happened. Leave empty for right now.")
    var date: Date?

    @Parameter(title: "Notes", description: "Free-form notes to keep with the entry.")
    var notes: String?

    @Parameter(title: "Full Tank", description: "Whether the tank was filled completely.", default: true)
    var isFullTank: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$volume) units of fuel at \(\.$pricePerUnit) per unit") {
            \.$vehicle
            \.$location
            \.$odometer
            \.$date
            \.$notes
            \.$isFullTank
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        guard volume > 0 else { throw FuelLogIntentError.missingVolume }
        guard pricePerUnit >= 0 else { throw FuelLogIntentError.missingPrice }

        let context = try openContext()
        let resolvedVehicle = try resolveVehicle(vehicle, in: context)
        let resolvedLocation = try resolveLocation(named: location, for: resolvedVehicle, in: context)

        let fillUp = FillUp(date: date ?? Date(), odometer: odometer, volume: volume, pricePerUnit: pricePerUnit, isFullTank: isFullTank, notes: notes ?? "", unit: resolvedVehicle.fuelUnit, vehicle: resolvedVehicle, location: resolvedLocation)
        context.insert(fillUp)
        if resolvedVehicle.fillUps == nil { resolvedVehicle.fillUps = [] }
        resolvedVehicle.fillUps?.append(fillUp)
        try finishLogging(for: resolvedVehicle, in: context)

        let summary = String(localized: "Logged \(volume.formatted()) \(resolvedVehicle.fuelUnit.displayName) for \(resolvedVehicle.name). Total cost: \((volume * pricePerUnit).formatted(.currency(code: resolvedVehicle.currencyRaw))).")
        return .result(value: summary, dialog: "\(summary)")
    }
}

struct LogChargeIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Charge"
    static let description = IntentDescription("Logs a finished EV charging session for a plug-in vehicle: the energy in kWh, the price per kWh, and optionally the charger, battery levels and duration. To start or stop timing a session that is happening now, use Charging Session instead.", searchKeywords: ["EV", "electric", "plug in", "kWh", "charger", "supercharger"])

    @Parameter(title: "Vehicle", description: "The vehicle to use. Leave empty for the vehicle shown on the dashboard.")
    var vehicle: VehicleEntity?

    @Parameter(title: "Energy (kWh)", description: "Energy added during the charging session, in kilowatt-hours.")
    var energy: Double

    @Parameter(title: "Price per kWh", description: "Price paid per kilowatt-hour.")
    var pricePerKWh: Double

    @Parameter(title: "Charger", description: "Where the car was charged: at home, a public Level 2 charger or a DC fast charger.")
    var chargerType: ChargerType?

    @Parameter(title: "Odometer", description: "Odometer reading at the time, in the vehicle's distance unit.")
    var odometer: Double?

    @Parameter(title: "Starting Charge (%)", description: "Battery level when charging started, in percent.")
    var startSoC: Double?

    @Parameter(title: "Ending Charge (%)", description: "Battery level when charging finished, in percent.")
    var endSoC: Double?

    @Parameter(title: "Duration (minutes)", description: "How long the charging session lasted, in minutes.")
    var durationMinutes: Int?

    @Parameter(title: "Session Fee", description: "Flat fee charged for the session on top of the energy, in the vehicle's currency.")
    var sessionFee: Double?

    @Parameter(title: "Location", description: "Name of the station or place, such as Costco or Shell on Main Street. A saved station with the same name is reused.")
    var location: String?

    @Parameter(title: "Date", description: "When it happened. Leave empty for right now.")
    var date: Date?

    @Parameter(title: "Notes", description: "Free-form notes to keep with the entry.")
    var notes: String?

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$energy) kWh at \(\.$pricePerKWh) per kWh") {
            \.$vehicle
            \.$chargerType
            \.$location
            \.$odometer
            \.$startSoC
            \.$endSoC
            \.$durationMinutes
            \.$sessionFee
            \.$date
            \.$notes
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        guard energy > 0 else { throw FuelLogIntentError.missingEnergy }
        guard pricePerKWh >= 0 else { throw FuelLogIntentError.missingPrice }

        let context = try openContext()
        let resolvedVehicle = try resolveVehicle(vehicle, in: context, preferPlugIn: true)
        guard resolvedVehicle.fuelType == .electric || resolvedVehicle.fuelType == .plugInHybrid else {
            throw FuelLogIntentError.vehicleCannotCharge(resolvedVehicle.name)
        }
        let resolvedLocation = try resolveLocation(named: location, for: resolvedVehicle, in: context)

        // Charges are stored as kWh fill-ups, always "full" - mirrors AddFillUpView.
        let fee = (sessionFee ?? 0) > 0 ? sessionFee : nil
        let charge = FillUp(date: date ?? Date(), odometer: odometer, volume: energy, pricePerUnit: pricePerKWh, isFullTank: true, notes: notes ?? "", unit: .kwh, vehicle: resolvedVehicle, location: resolvedLocation, chargerType: chargerType, startSoC: startSoC, endSoC: endSoC, durationMinutes: durationMinutes, sessionFee: fee)
        context.insert(charge)
        if resolvedVehicle.fillUps == nil { resolvedVehicle.fillUps = [] }
        resolvedVehicle.fillUps?.append(charge)
        try finishLogging(for: resolvedVehicle, in: context)

        let summary = String(localized: "Logged \(energy.formatted()) kWh for \(resolvedVehicle.name). Total cost: \(charge.totalCost.formatted(.currency(code: resolvedVehicle.currencyRaw))).")
        return .result(value: summary, dialog: "\(summary)")
    }
}

struct LogServiceIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Service"
    static let description = IntentDescription("Logs maintenance or a service visit for one of your vehicles, such as an oil change, tire rotation or repair, with its cost and odometer reading.", searchKeywords: ["oil change", "maintenance", "repair", "mechanic", "tires", "brakes"])

    @Parameter(title: "Vehicle", description: "The vehicle to use. Leave empty for the vehicle shown on the dashboard.")
    var vehicle: VehicleEntity?

    @Parameter(title: "Service Type", description: "The kind of service or maintenance performed.")
    var type: ServiceType

    @Parameter(title: "Cost", description: "What the service cost in total, in the vehicle's currency.")
    var cost: Double

    @Parameter(title: "Odometer", description: "Odometer reading at the time, in the vehicle's distance unit.")
    var odometer: Double

    @Parameter(title: "Location", description: "Name of the station or place, such as Costco or Shell on Main Street. A saved station with the same name is reused.")
    var location: String?

    @Parameter(title: "Date", description: "When it happened. Leave empty for right now.")
    var date: Date?

    @Parameter(title: "Notes", description: "Free-form notes to keep with the entry.")
    var notes: String?

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$type) service for \(\.$cost)") {
            \.$vehicle
            \.$location
            \.$odometer
            \.$date
            \.$notes
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        // App Shortcuts are declared statically, so this one can't be hidden
        // when service logging is off (see ServiceLogging); it declines instead.
        guard ServiceLogging.isEnabled else { throw FuelLogIntentError.serviceLoggingOff }
        let context = try openContext()
        let resolvedVehicle = try resolveVehicle(vehicle, in: context)
        let resolvedLocation = try resolveLocation(named: location, for: resolvedVehicle, in: context)

        let record = ServiceRecord(date: date ?? Date(), odometer: odometer, type: type, cost: cost, notes: notes ?? "", vehicle: resolvedVehicle, location: resolvedLocation)
        context.insert(record)
        if resolvedVehicle.services == nil { resolvedVehicle.services = [] }
        resolvedVehicle.services?.append(record)
        try finishLogging(for: resolvedVehicle, in: context)

        let summary = String(localized: "Logged \(type.displayName) for \(resolvedVehicle.name) at \(cost.formatted(.currency(code: resolvedVehicle.currencyRaw))).")
        return .result(value: summary, dialog: "\(summary)")
    }
}

// MARK: - Question intents

struct GetFuelSpendIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Fuel Spend"
    static let description = IntentDescription("Totals what was spent on fuel and charging for a vehicle over a period, such as this month or this year, with the number of fill-ups and the volume.", searchKeywords: ["cost", "money", "expenses", "budget", "spent"])

    @Parameter(title: "Vehicle", description: "The vehicle to use. Leave empty for the vehicle shown on the dashboard.")
    var vehicle: VehicleEntity?

    @Parameter(title: "Period", description: "Which date range to total.", default: .thisMonth)
    var period: ReportPeriod

    static var parameterSummary: some ParameterSummary {
        Summary("Get fuel spend \(\.$period)") {
            \.$vehicle
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Double> & ProvidesDialog & ShowsSnippetView {
        let context = try openContext()
        let resolvedVehicle = try resolveVehicle(vehicle, in: context)
        let summary = FuelSpendSummary(vehicle: resolvedVehicle, interval: period.dateInterval())
        let name = resolvedVehicle.name
        let when = period.spokenPhrase()
        let total = VehicleFacts.currency(summary.totalCost, for: resolvedVehicle)

        var spoken: String
        if summary.entryCount == 0 {
            spoken = String(localized: "Nothing was logged for \(name) \(when).")
        } else if summary.chargeCount == 0 {
            let volume = "\(VehicleFacts.volume(summary.fuelVolume)) \(resolvedVehicle.fuelUnit.displayName.lowercased())"
            spoken = String(localized: "You spent \(total) on fuel for \(name) \(when), across \(summary.fillUpCount) fill-ups and \(volume).")
        } else if summary.fillUpCount == 0 {
            let energy = "\(VehicleFacts.volume(summary.energyKWh)) kWh"
            spoken = String(localized: "You spent \(total) charging \(name) \(when), across \(summary.chargeCount) sessions and \(energy).")
        } else {
            let fuel = VehicleFacts.currency(summary.fuelCost, for: resolvedVehicle)
            let charging = VehicleFacts.currency(summary.chargeCost, for: resolvedVehicle)
            spoken = String(localized: "You spent \(total) on \(name) \(when): \(fuel) on fuel and \(charging) on charging.")
        }

        // Budgets are monthly figures, so they only belong in this month's answer.
        let budgets = period == .thisMonth ? resolvedVehicle.budgetProgresses() : []
        for budget in budgets {
            let target = VehicleFacts.currency(budget.budget, for: resolvedVehicle)
            let difference = VehicleFacts.currency(abs(budget.remaining), for: resolvedVehicle)
            let sentence: String
            switch (budget.kind, budget.isOver) {
            case (.fuel, true): sentence = String(localized: "That is \(difference) over the \(target) monthly fuel budget.")
            case (.fuel, false): sentence = String(localized: "That leaves \(difference) of the \(target) monthly fuel budget.")
            case (.charging, true): sentence = String(localized: "That is \(difference) over the \(target) monthly charging budget.")
            case (.charging, false): sentence = String(localized: "That leaves \(difference) of the \(target) monthly charging budget.")
            }
            spoken += " " + sentence
        }

        let card = FuelSpendSnippetView(vehicleName: name, periodName: period.displayName, summary: summary, currencyCode: resolvedVehicle.currencyRaw, fuelUnitName: resolvedVehicle.fuelUnit.displayName.lowercased(), budgets: budgets)
        return .result(value: summary.totalCost, dialog: "\(spoken)", view: card)
    }
}

struct GetFuelEconomyIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Fuel Economy"
    static let description = IntentDescription("Gives a vehicle's average fuel economy (such as MPG, L/100 km or mi/kWh) measured from its full-tank fill-ups.", searchKeywords: ["MPG", "mileage", "efficiency", "consumption", "L/100km"])

    @Parameter(title: "Vehicle", description: "The vehicle to use. Leave empty for the vehicle shown on the dashboard.")
    var vehicle: VehicleEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Get fuel economy for \(\.$vehicle)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let context = try openContext()
        let resolvedVehicle = try resolveVehicle(vehicle, in: context)
        let name = resolvedVehicle.name
        guard let efficiency = VehicleFacts.efficiencyText(for: resolvedVehicle) else {
            let none = String(localized: "There aren't enough full-tank fill-ups to measure \(name)'s fuel economy yet.")
            return .result(value: none, dialog: "\(none)")
        }
        return .result(value: efficiency, dialog: "\(name) averages \(efficiency) across its full-tank fill-ups.")
    }
}

struct GetLastFillUpIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Last Fill-Up"
    static let description = IntentDescription("Gives the most recent fill-up or charge for a vehicle: when it was, the station, the amount and the cost.", searchKeywords: ["last time", "refuel", "recent", "latest"])

    @Parameter(title: "Vehicle", description: "The vehicle to use. Leave empty for the vehicle shown on the dashboard.")
    var vehicle: VehicleEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Get the last fill-up for \(\.$vehicle)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let context = try openContext()
        let resolvedVehicle = try resolveVehicle(vehicle, in: context)
        let name = resolvedVehicle.name
        guard let last = VehicleFacts.lastEntry(for: resolvedVehicle) else {
            let none = String(localized: "No fill-ups have been logged for \(name) yet.")
            return .result(value: none, dialog: "\(none)")
        }
        let when = last.date.formatted(.relative(presentation: .named))
        let cost = VehicleFacts.currency(last.totalCost, for: resolvedVehicle)
        let amount = last.unit == .kwh
            ? "\(VehicleFacts.volume(last.volume)) kWh"
            : "\(VehicleFacts.volume(last.volume)) \(resolvedVehicle.fuelUnit.displayName.lowercased())"
        let place = last.location?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        let sentence: String
        switch (last.unit == .kwh, place.isEmpty) {
        case (false, false): sentence = String(localized: "\(name) was last filled up \(when) at \(place): \(amount) for \(cost).")
        case (false, true): sentence = String(localized: "\(name) was last filled up \(when): \(amount) for \(cost).")
        case (true, false): sentence = String(localized: "\(name) was last charged \(when) at \(place): \(amount) for \(cost).")
        case (true, true): sentence = String(localized: "\(name) was last charged \(when): \(amount) for \(cost).")
        }
        return .result(value: sentence, dialog: "\(sentence)")
    }
}

struct GetVehicleStatusIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Vehicle Status"
    static let description = IntentDescription("Gives a vehicle's latest odometer reading, its average economy and its next maintenance, including whether any service is due now.", searchKeywords: ["odometer", "mileage", "service due", "oil change due", "maintenance", "how is my car", "how's my car doing", "check up"])

    @Parameter(title: "Vehicle", description: "The vehicle to use. Leave empty for the vehicle shown on the dashboard.")
    var vehicle: VehicleEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Get the status of \(\.$vehicle)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog & ShowsSnippetView {
        let context = try openContext()
        let resolvedVehicle = try resolveVehicle(vehicle, in: context)
        let name = resolvedVehicle.name
        let odometer = VehicleFacts.odometerText(for: resolvedVehicle)
        let efficiency = VehicleFacts.efficiencyText(for: resolvedVehicle)
        let maintenance = VehicleFacts.maintenanceSentence(for: resolvedVehicle)

        let sentence: String
        if let odometer {
            sentence = String(localized: "\(name) is at \(odometer). \(maintenance)")
        } else {
            sentence = String(localized: "No odometer reading has been logged for \(name) yet. \(maintenance)")
        }
        let card = VehicleStatusSnippetView(vehicleName: name, odometerText: odometer, efficiencyText: efficiency, maintenanceText: maintenance, maintenanceDue: resolvedVehicle.isMaintenanceDue)
        return .result(value: sentence, dialog: "\(sentence)", view: card)
    }
}

// MARK: - Open intent

struct OpenVehicleIntent: OpenIntent {
    static let title: LocalizedStringResource = "Open Vehicle"
    static let description = IntentDescription("Opens Fuel Log and shows one of your vehicles on the dashboard.")

    @Parameter(title: "Vehicle", description: "The vehicle to show.")
    var target: VehicleEntity

    @MainActor
    func perform() async throws -> some IntentResult {
        // ContentView reads this via @AppStorage, so the dashboard switches live.
        UserDefaults.standard.set(target.id.uuidString, forKey: "lastSelectedVehicleID")
        return .result()
    }
}

// MARK: - Ask Fuel Log (on-device assistant)

struct AskFuelLogIntent: AppIntent {
    static let title: LocalizedStringResource = "Ask Fuel Log"
    static let description = IntentDescription("Answers an open question about your logged fuel, charging, service history or vehicles, such as the cheapest station or the longest gap between fill-ups. Answered on-device from your own log. For spend, economy, the last fill-up or vehicle status, the dedicated Fuel Log tools are more precise.", searchKeywords: ["question", "history", "cheapest", "compare", "trend"])

    @Parameter(title: "Question", description: "The person's question, in plain language, such as \"Which station is cheapest?\"", requestValueDialog: "What would you like to know?")
    var question: String

    static var parameterSummary: some ParameterSummary {
        Summary("Ask Fuel Log \(\.$question)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        guard #available(iOS 26.0, *), FuelLogAssistant.isAvailable else {
            throw FuelLogIntentError.assistantUnavailable
        }
        let answer = try await FuelLogAssistant.answer(question)
        return .result(value: answer, dialog: "\(answer)")
    }
}

// MARK: - Donations

/// Tells the system about actions taken inside the app, so Siri and Apple
/// Intelligence learn habits ("log fuel" every Saturday morning) and can
/// suggest or disambiguate them later.
enum IntentDonations {
    @MainActor
    static func fillUpLogged(_ fillUp: FillUp, vehicle: Vehicle) {
        let entity = VehicleEntity(vehicle: vehicle)
        if fillUp.unit == .kwh {
            let intent = LogChargeIntent()
            intent.vehicle = entity
            intent.energy = fillUp.volume
            intent.pricePerKWh = fillUp.pricePerUnit
            intent.chargerType = fillUp.chargerType
            donate(intent)
        } else {
            let intent = LogFuelIntent()
            intent.vehicle = entity
            intent.volume = fillUp.volume
            intent.pricePerUnit = fillUp.pricePerUnit
            intent.isFullTank = fillUp.isFullTank
            donate(intent)
        }
    }

    @MainActor
    static func serviceLogged(_ record: ServiceRecord, vehicle: Vehicle) {
        let intent = LogServiceIntent()
        intent.vehicle = VehicleEntity(vehicle: vehicle)
        intent.type = record.type
        intent.cost = record.cost
        intent.odometer = record.odometer
        donate(intent)
    }

    /// The person switched the dashboard to this vehicle. Repeated at the same
    /// time of day, that lets Siri suggest "Open <vehicle>" before they ask.
    @MainActor
    static func vehicleOpened(_ vehicle: Vehicle) {
        let intent = OpenVehicleIntent()
        intent.target = VehicleEntity(vehicle: vehicle)
        donate(intent)
    }

    /// A charging session was started from inside the app (not by Siri).
    @MainActor
    static func chargingStarted(vehicle: Vehicle, chargerType: ChargerType, powerKW: Double?, startSoC: Double?) {
        let intent = ChargingSessionIntent()
        intent.action = .start
        intent.vehicle = VehicleEntity(vehicle: vehicle)
        intent.chargerType = chargerType
        intent.powerKW = powerKW
        intent.startSoC = startSoC
        donate(intent)
    }

    /// The running charging session was stopped from inside the app.
    @MainActor
    static func chargingStopped() {
        let intent = ChargingSessionIntent()
        intent.action = .stop
        donate(intent)
    }

    private static func donate(_ intent: some AppIntent) {
        Task { _ = try? await IntentDonationManager.shared.donate(intent: intent) }
    }
}

// MARK: - Charging session (Live Activity)

enum ChargingAction: String, AppEnum {
    case start
    case stop

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Charging Action"
    static let caseDisplayRepresentations: [ChargingAction: DisplayRepresentation] = [
        .start: DisplayRepresentation(title: "Start", subtitle: "Begin timing a new charging session"),
        .stop: DisplayRepresentation(title: "Stop", subtitle: "End the running session and open it ready to log")
    ]
}

/// "Start charging" / "Stop charging": runs the charging session that the
/// Live Activity tracks. Opens the app so the activity can start, and so a
/// stop lands straight in the prefilled Add Charge form.
struct ChargingSessionIntent: AppIntent {
    static let title: LocalizedStringResource = "Charging Session"
    static let description = IntentDescription("Starts or stops a charging session for a plug-in vehicle. While charging, a Live Activity shows the elapsed time and estimated energy; stopping opens the charge ready to log.")
    static let openAppWhenRun = true

    @Parameter(title: "Action", description: "Start a new charging session or stop the current one.")
    var action: ChargingAction

    @Parameter(title: "Vehicle", description: "The plug-in vehicle to charge. Leave empty for the vehicle shown on the dashboard.")
    var vehicle: VehicleEntity?

    @Parameter(title: "Charger", description: "Where the car is charging: at home, a public Level 2 charger or a DC fast charger.", default: .home)
    var chargerType: ChargerType

    @Parameter(title: "Power (kW)", description: "Charger power in kilowatts, used to estimate the energy added.")
    var powerKW: Double?

    @Parameter(title: "Starting Charge (%)", description: "Battery level when plugged in, in percent.")
    var startSoC: Double?

    static var parameterSummary: some ParameterSummary {
        Switch(\.$action) {
            Case(.start) {
                Summary("\(\.$action) charging \(\.$vehicle)") {
                    \.$chargerType
                    \.$powerKW
                    \.$startSoC
                }
            }
            DefaultCase {
                Summary("\(\.$action) charging")
            }
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let coordinator = ChargingSessionCoordinator.shared
        switch action {
        case .start:
            let context = try openContext()
            let resolvedVehicle = try resolveVehicle(vehicle, in: context, preferPlugIn: true)
            guard resolvedVehicle.fuelType == .electric || resolvedVehicle.fuelType == .plugInHybrid else {
                throw FuelLogIntentError.vehicleCannotCharge(resolvedVehicle.name)
            }
            coordinator.start(vehicle: resolvedVehicle, chargerType: chargerType, powerKW: powerKW ?? chargerType.typicalPowerKW, startSoC: startSoC, pricePerKWh: nil, ratePlanName: nil, donate: false)
            return .result(dialog: "Charging \(resolvedVehicle.name). I'll keep track of the time; say stop charging when you unplug.")
        case .stop:
            guard let session = coordinator.finish(donate: false) else { throw FuelLogIntentError.noChargingSession }
            QuickActionManager.shared.requestFromMenu(.finishCharging)
            let estimate = session.estimate()
            let duration = FillUp.durationText(minutes: estimate.elapsedMinutes)
            if let kWh = estimate.kWh {
                let energy = "\(VehicleFacts.volume(kWh)) kWh"
                return .result(dialog: "Stopped charging \(session.vehicleName) after \(duration), about \(energy). The charge is ready to log.")
            }
            return .result(dialog: "Stopped charging \(session.vehicleName) after \(duration). The charge is ready to log.")
        }
    }
}

// MARK: - Siri tools (Siri AI, iOS 27.3)

// The intents below are tools Siri's model can call mid-conversation. Once an
// app has any tool, its App Shortcuts phrases stop reaching Siri (they still
// work in Spotlight and the Action button), so every shortcut's job must be
// covered by a tool. Conformances are gated so the intents keep shipping
// unchanged on earlier releases. Log Fuel, Log Charge, Log Service and
// Charging Session have too many parameters (or a charger enum with stored
// raw values) for Siri, so their tools are the Siri-only versions in
// SiriTools.swift instead.
@available(iOS 27.3, macOS 27.3, visionOS 27.3, *) extension GetFuelSpendIntent: ToolIntent {}
@available(iOS 27.3, macOS 27.3, visionOS 27.3, *) extension GetFuelEconomyIntent: ToolIntent {}
@available(iOS 27.3, macOS 27.3, visionOS 27.3, *) extension GetLastFillUpIntent: ToolIntent {}
@available(iOS 27.3, macOS 27.3, visionOS 27.3, *) extension GetVehicleStatusIntent: ToolIntent {}
@available(iOS 27.3, macOS 27.3, visionOS 27.3, *) extension OpenVehicleIntent: ToolIntent {}
@available(iOS 27.3, macOS 27.3, visionOS 27.3, *) extension AskFuelLogIntent: ToolIntent {}

// MARK: - App Shortcuts

struct FuelLogShortcuts: AppShortcutsProvider {
    @AppShortcutsBuilder
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: LogFuelIntent(),
            phrases: [
                "Log fuel in \(.applicationName)",
                "Add a fill up to \(.applicationName)",
                "Log gas in \(.applicationName)"
            ],
            shortTitle: "Log Fuel",
            systemImageName: "fuelpump.fill"
        )
        AppShortcut(
            intent: LogChargeIntent(),
            phrases: [
                "Log a charge in \(.applicationName)",
                "Add a charge to \(.applicationName)",
                "Log charging in \(.applicationName)"
            ],
            shortTitle: "Log Charge",
            systemImageName: "bolt.car.fill"
        )
        AppShortcut(
            intent: LogServiceIntent(),
            phrases: [
                "Log service in \(.applicationName)",
                "Add maintenance to \(.applicationName)",
                "Log an oil change in \(.applicationName)"
            ],
            shortTitle: "Log Service",
            systemImageName: "wrench.and.screwdriver.fill"
        )
        AppShortcut(
            intent: GetFuelSpendIntent(),
            phrases: [
                "How much did I spend on fuel in \(.applicationName)",
                "What did I spend on gas in \(.applicationName)",
                "Show my fuel costs in \(.applicationName)",
                "Fuel spend in \(.applicationName)"
            ],
            shortTitle: "Fuel Spend",
            systemImageName: "dollarsign.circle.fill"
        )
        AppShortcut(
            intent: GetFuelEconomyIntent(),
            phrases: [
                "What's my fuel economy in \(.applicationName)",
                "What's my MPG in \(.applicationName)",
                "Show fuel efficiency in \(.applicationName)"
            ],
            shortTitle: "Fuel Economy",
            systemImageName: "leaf.fill"
        )
        AppShortcut(
            intent: GetLastFillUpIntent(),
            phrases: [
                "When did I last fill up in \(.applicationName)",
                "Show my last fill-up in \(.applicationName)",
                "When did I last charge in \(.applicationName)"
            ],
            shortTitle: "Last Fill-Up",
            systemImageName: "clock.arrow.circlepath"
        )
        AppShortcut(
            intent: GetVehicleStatusIntent(),
            phrases: [
                "What's my odometer in \(.applicationName)",
                "Is maintenance due in \(.applicationName)",
                "Vehicle status in \(.applicationName)"
            ],
            shortTitle: "Vehicle Status",
            systemImageName: "car.fill"
        )
        AppShortcut(
            intent: OpenVehicleIntent(),
            phrases: [
                "Open \(\.$target) in \(.applicationName)",
                "Show \(\.$target) in \(.applicationName)"
            ],
            shortTitle: "Open Vehicle",
            systemImageName: "car.2.fill"
        )
        AppShortcut(
            intent: AskFuelLogIntent(),
            phrases: [
                "Ask \(.applicationName)",
                "Ask \(.applicationName) a question"
            ],
            shortTitle: "Ask Fuel Log",
            systemImageName: "apple.intelligence"
        )
        AppShortcut(
            intent: ChargingSessionIntent(),
            phrases: [
                "\(\.$action) charging in \(.applicationName)",
                "\(\.$action) a charging session in \(.applicationName)"
            ],
            shortTitle: "Charging Session",
            systemImageName: "bolt.car.fill"
        )
    }
}
