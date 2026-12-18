// xcode: set sdk=iOS

//
//  SiriTools.swift
//  Fuel Log
//
//  Tools that exist only for Siri AI (iOS 27.3): maintenance schedules that
//  Siri's model writes itself ("remind me to rotate the tires every 7,500
//  miles"), and a trip cost estimate. The older intents in AppIntents.swift
//  are tools too, through gated conformances.
//
//  Type names and property names are a public contract with saved shortcuts -
//  add to them, don't rename.
//

import Foundation
import CoreData
import AppIntents
import FuelLogShared

// MARK: - Maintenance schedule (written by the model)

/// A maintenance schedule as a plain value: what it's for and how often. Siri
/// writes one from what the person said; Get Maintenance Schedules returns the
/// same shape, so the model can read a schedule and hand back a changed one.
@available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
@AppEntity(.generable)
struct MaintenanceScheduleDetails {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Maintenance Schedule"

    @Property(title: "Name", description: "What the schedule is for, in a few words, such as Oil Change, Tire Rotation or Cabin Air Filter.")
    var name: String

    @Property(title: "Service Type", description: "The kind of service that, once logged, restarts this schedule. Use General for anything that isn't an oil change, tires, brakes, battery, fluids or AdBlue / DEF.")
    var serviceType: ServiceType

    @Property(title: "Distance Interval", description: "Distance between services, in the vehicle's odometer unit (miles or kilometers), such as 7500. Leave empty when the schedule only goes by time.")
    var distanceInterval: Double?

    @Property(title: "Month Interval", description: "Whole months between services, such as 12. Leave empty when the schedule only goes by distance.")
    var monthInterval: Int?

    @Property(title: "Status", description: "Read-only: whether this service is due and when, as Get Maintenance Schedules reports it, such as \"Due in 1,200 miles\". Leave empty when setting a schedule.")
    var status: String?

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: status.map { "\($0)" })
    }

    init() {}

    init(schedule: MaintenanceSchedule, status: String?) {
        self.init()
        name = schedule.name
        serviceType = schedule.serviceType
        distanceInterval = schedule.distanceInterval
        monthInterval = schedule.monthInterval
        self.status = status
    }
}

@available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
@AppIntent(.tool)
struct SetMaintenanceScheduleIntent {
    static let title: LocalizedStringResource = "Set Maintenance Schedule"
    static let description = IntentDescription(
        "Adds a maintenance schedule to a vehicle, or changes the interval of the schedule with the same name, so Fuel Log reminds you when that service is due. Changing an existing schedule asks for confirmation first.",
        searchKeywords: ["remind", "reminder", "every", "interval", "service schedule", "oil change"]
    )

    @Parameter(title: "Vehicle", description: "The vehicle the schedule is for. Leave empty for the vehicle shown on the dashboard.")
    var vehicle: VehicleEntity?

    @Parameter(title: "Schedule", description: "The schedule to set: a name, the service type that resets it, and a distance interval, a month interval or both. For example, Tire Rotation every 7,500 miles or 12 months.")
    var schedule: MaintenanceScheduleDetails

    static var parameterSummary: some ParameterSummary {
        Summary("Set \(\.$schedule) for \(\.$vehicle)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<MaintenanceScheduleDetails> & ProvidesDialog {
        let name = schedule.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw SiriToolError.scheduleNeedsName }
        let distance = (schedule.distanceInterval ?? 0) > 0 ? schedule.distanceInterval : nil
        let months = (schedule.monthInterval ?? 0) > 0 ? schedule.monthInterval : nil
        guard distance != nil || months != nil else { throw SiriToolError.scheduleNeedsInterval(name) }

        let context = try openContext()
        let resolvedVehicle = try resolveVehicle(vehicle, in: context)
        let unit = resolvedVehicle.odometerUnit
        var updated = MaintenanceSchedule(name: name, serviceType: schedule.serviceType, distanceInterval: distance, monthInterval: months)

        let existing = resolvedVehicle.maintenanceSchedules.first { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }
        if let existing {
            let before = existing.intervalDescription(odometerUnit: unit)
            let after = updated.intervalDescription(odometerUnit: unit)
            try await requestConfirmation(
                actionName: .set,
                dialog: "\(resolvedVehicle.name)'s \(existing.name) is currently \(before.lowercased()). Change it to \(after.lowercased())?"
            )
            updated.id = existing.id
            updated.name = existing.name
        }

        if updated.isPrimary {
            // The main schedule lives in the vehicle's interval fields, where
            // zero means "no rule"; its service type is fixed by the fuel type.
            resolvedVehicle.maintenanceInterval = distance ?? 0
            resolvedVehicle.maintenanceIntervalMonths = Double(months ?? 0)
        } else {
            var extras = resolvedVehicle.extraMaintenanceSchedules
            if let index = extras.firstIndex(where: { $0.id == updated.id }) {
                extras[index] = updated
            } else {
                extras.append(updated)
            }
            resolvedVehicle.extraMaintenanceSchedules = extras
        }
        try finishLogging(for: resolvedVehicle, in: context)

        let saved = resolvedVehicle.maintenanceSchedules.first { $0.id == updated.id } ?? updated
        let status = SiriToolText.status(of: resolvedVehicle.maintenanceStatus(for: saved), vehicle: resolvedVehicle)
        let interval = saved.intervalDescription(odometerUnit: unit).lowercased()
        let dialog: IntentDialog = existing == nil
            ? "Added \(saved.name) for \(resolvedVehicle.name), \(interval). \(status)."
            : "Changed \(saved.name) for \(resolvedVehicle.name) to \(interval). \(status)."
        return .result(value: MaintenanceScheduleDetails(schedule: saved, status: status), dialog: dialog)
    }
}

@available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
@AppIntent(.tool)
struct GetMaintenanceSchedulesIntent {
    static let title: LocalizedStringResource = "Get Maintenance Schedules"
    static let description = IntentDescription(
        "Lists every maintenance schedule for a vehicle, such as oil changes and tire rotations, with each one's interval and when it's next due.",
        searchKeywords: ["maintenance", "service schedule", "when is", "due", "reminders"]
    )

    @Parameter(title: "Vehicle", description: "The vehicle to list. Leave empty for the vehicle shown on the dashboard.")
    var vehicle: VehicleEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Get maintenance schedules for \(\.$vehicle)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<[MaintenanceScheduleDetails]> & ProvidesDialog {
        let context = try openContext()
        let resolvedVehicle = try resolveVehicle(vehicle, in: context)
        let unit = resolvedVehicle.odometerUnit
        let schedules = resolvedVehicle.maintenanceSchedules.filter(\.isEnabled)
        guard !schedules.isEmpty else {
            return .result(value: [], dialog: "\(resolvedVehicle.name) has no maintenance schedules.")
        }
        let details = schedules.map { schedule in
            MaintenanceScheduleDetails(
                schedule: schedule,
                status: SiriToolText.status(of: resolvedVehicle.maintenanceStatus(for: schedule), vehicle: resolvedVehicle)
            )
        }
        let lines = zip(schedules, details).map { schedule, detail in
            "\(schedule.name): \(schedule.intervalDescription(odometerUnit: unit).lowercased()), \((detail.status ?? "").lowercased())"
        }
        let list = lines.formatted(.list(type: .and))
        return .result(value: details, dialog: "\(resolvedVehicle.name)'s maintenance: \(list).")
    }
}

// MARK: - Trip cost

@available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
@AppIntent(.tool)
struct EstimateTripCostIntent {
    static let title: LocalizedStringResource = "Estimate Trip Cost"
    static let description = IntentDescription(
        "Estimates what a drive of a given distance would cost in fuel or charging for a vehicle, from what it has actually cost per mile or kilometer across everything logged.",
        searchKeywords: ["trip", "road trip", "drive", "how much", "budget", "journey"]
    )

    @Parameter(title: "Vehicle", description: "The vehicle making the trip. Leave empty for the vehicle shown on the dashboard.")
    var vehicle: VehicleEntity?

    @Parameter(title: "Distance", description: "Length of the trip in the vehicle's odometer unit (miles or kilometers), such as 320. For a round trip, pass the total both ways.")
    var distance: Double

    static var parameterSummary: some ParameterSummary {
        Summary("Estimate the cost of driving \(\.$distance) in \(\.$vehicle)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Double> & ProvidesDialog {
        guard distance > 0 else { throw SiriToolError.tripNeedsDistance }
        let context = try openContext()
        let resolvedVehicle = try resolveVehicle(vehicle, in: context)
        // Same cost-per-distance the Ask Fuel Log assistant reports: every
        // fill-up and charge over the distance the odometer readings span.
        let tracked = resolvedVehicle.totalDistanceLogged
        let spent = FuelSpendSummary(vehicle: resolvedVehicle, interval: nil).totalCost
        guard tracked > 0, spent > 0 else { throw SiriToolError.notEnoughHistory(resolvedVehicle.name) }

        let perUnit = spent / tracked
        let cost = perUnit * distance
        let unit = resolvedVehicle.odometerUnit.displayName.lowercased()
        let trip = "\(Int(distance.rounded()).formatted()) \(unit)"
        let total = VehicleFacts.currency(cost, for: resolvedVehicle)
        let rate = perUnit.formatted(.currency(code: resolvedVehicle.currencyRaw).precision(.fractionLength(2...3)))
        let dialog: IntentDialog = resolvedVehicle.odometerUnit == .miles
            ? "\(trip) in \(resolvedVehicle.name) would cost about \(total), at the \(rate) a mile it has averaged so far."
            : "\(trip) in \(resolvedVehicle.name) would cost about \(total), at the \(rate) a kilometer it has averaged so far."
        return .result(value: cost, dialog: dialog)
    }
}

// MARK: - Helpers

enum SiriToolError: Swift.Error, CustomLocalizedStringResourceConvertible {
    case scheduleNeedsName
    case scheduleNeedsInterval(String)
    case tripNeedsDistance
    case notEnoughHistory(String)

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .scheduleNeedsName: return "The schedule needs a name, such as Tire Rotation."
        case .scheduleNeedsInterval(let name): return "How often should \(name) happen? Give a distance, a number of months, or both."
        case .tripNeedsDistance: return "How long is the trip? Give a distance greater than zero."
        case .notEnoughHistory(let name): return "\(name) doesn't have enough fill-ups with odometer readings yet to estimate a trip's cost."
        }
    }
}

enum SiriToolText {
    /// "Due now" / "Due in 1,200 miles" / "Due by Feb 3, 2027" / "Not tracked yet".
    static func status(of status: MaintenanceStatus, vehicle: Vehicle) -> String {
        if status.isDue { return String(localized: "Due now") }
        if let remaining = status.remainingDistance, remaining > 0 {
            let distance = "\(Int(remaining).formatted()) \(vehicle.odometerUnit.displayName.lowercased())"
            return String(localized: "Due in \(distance)")
        }
        if let dueDate = status.dueDate {
            return String(localized: "Due by \(dueDate.formatted(date: .abbreviated, time: .omitted))")
        }
        return String(localized: "Not tracked yet; log this service once to start it")
    }
}

// MARK: - Logging (written by the model)
//
// Siri's versions of Log Fuel, Log Charge, Log Service and Charging Session.
// Those intents keep their long parameter lists unchanged for saved shortcuts
// and are no longer tools; these take a vehicle plus one value the model
// writes, then hand off to the original intent so the saving logic lives in
// one place.

/// Where a car charges, as Siri sees it. ChargerType's raw values are stored
/// data ("Public Level 2") and can't change, so Siri gets clean identifiers
/// that map onto it.
@available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
enum ChargerKind: String, AppEnum {
    case home
    case publicCharger
    case dcFast

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Charger"
    static let caseDisplayRepresentations: [ChargerKind: DisplayRepresentation] = [
        .home: DisplayRepresentation(title: "Home", subtitle: "Charging at home, on your own charger or outlet", synonyms: ["home charger", "garage", "wall box"]),
        .publicCharger: DisplayRepresentation(title: "Public Charger", subtitle: "A public Level 2 charger, such as at work, a store or a parking garage", synonyms: ["Level 2", "public Level 2", "destination charger"]),
        .dcFast: DisplayRepresentation(title: "DC Fast Charger", subtitle: "A DC fast charger, such as a Supercharger or on a highway", synonyms: ["DC fast", "fast charger", "supercharger", "rapid charger"])
    ]

    var chargerType: ChargerType {
        switch self {
        case .home: return .home
        case .publicCharger: return .publicLevel2
        case .dcFast: return .dcFast
        }
    }
}

@available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
@AppEntity(.generable)
struct FuelFillUpDetails {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Fill-Up"

    @Property(title: "Volume", description: "Fuel added, in the vehicle's fuel unit (gallons or liters, or kilograms for a hydrogen car), such as 11.2.")
    var volume: Double

    @Property(title: "Price per Unit", description: "Price paid per gallon or liter, in the vehicle's currency, such as 3.49. If the person gives only the total paid, divide it by the volume.")
    var pricePerUnit: Double

    @Property(title: "Full Tank", description: "Whether the tank was filled completely. Leave empty when the person didn't say; it counts as a full tank.")
    var isFullTank: Bool?

    @Property(title: "Odometer", description: "Odometer reading at the fill-up, in the vehicle's distance unit (miles or kilometers), such as 48210. Leave empty when not given.")
    var odometer: Double?

    @Property(title: "Station", description: "Name of the gas station or place, such as Costco or Shell on Main Street. A saved station with the same name is reused. Leave empty when not given.")
    var station: String?

    @Property(title: "Date", description: "When the fill-up happened. Leave empty for right now.")
    var date: Date?

    @Property(title: "Notes", description: "Anything else the person wants kept with the entry, in their words. Leave empty when there's nothing.")
    var notes: String?

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(volume.formatted()) at \(pricePerUnit.formatted())")
    }

    init() {}
}

@available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
@AppEntity(.generable)
struct ChargeDetails {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Charge"

    @Property(title: "Energy", description: "Energy added, in kilowatt-hours, such as 42.5.")
    var energy: Double

    @Property(title: "Price per kWh", description: "Price paid per kilowatt-hour, in the vehicle's currency, such as 0.18. Use 0 for free charging. If the person gives only the total paid, divide it by the energy.")
    var pricePerKWh: Double

    @Property(title: "Charger", description: "Where the car charged: at home, a public charger or a DC fast charger. Leave empty when not given.")
    var charger: ChargerKind?

    @Property(title: "Starting Charge", description: "Battery level when charging started, in percent from 0 to 100, such as 20. Leave empty when not given.")
    var startPercent: Double?

    @Property(title: "Ending Charge", description: "Battery level when charging finished, in percent from 0 to 100, such as 80. Leave empty when not given.")
    var endPercent: Double?

    @Property(title: "Duration", description: "How long the session lasted, in whole minutes, such as 45. Leave empty when not given.")
    var durationMinutes: Int?

    @Property(title: "Session Fee", description: "A flat fee for the session on top of the energy, in the vehicle's currency, such as 1.50. Leave empty when there was none.")
    var sessionFee: Double?

    @Property(title: "Odometer", description: "Odometer reading at the charge, in the vehicle's distance unit (miles or kilometers), such as 48210. Leave empty when not given.")
    var odometer: Double?

    @Property(title: "Station", description: "Name of the charging station or place, such as Electrify America at the mall. A saved station with the same name is reused. Leave empty when not given.")
    var station: String?

    @Property(title: "Date", description: "When the charge happened. Leave empty for right now.")
    var date: Date?

    @Property(title: "Notes", description: "Anything else the person wants kept with the entry, in their words. Leave empty when there's nothing.")
    var notes: String?

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(energy.formatted()) kWh")
    }

    init() {}
}

@available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
@AppEntity(.generable)
struct ServiceVisitDetails {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Service Visit"

    @Property(title: "Service Type", description: "The kind of service performed. Use General for anything that isn't an oil change, tires, brakes, battery, fluids or AdBlue / DEF.")
    var serviceType: ServiceType

    @Property(title: "Cost", description: "What the service cost in total, in the vehicle's currency, such as 89.99. Use 0 when it was free.")
    var cost: Double

    @Property(title: "Odometer", description: "Odometer reading at the service, in the vehicle's distance unit (miles or kilometers), such as 48210. Ask the person when they haven't said it.")
    var odometer: Double

    @Property(title: "Shop", description: "Name of the shop, dealer or place, such as Jiffy Lube or the Toyota dealer. Leave empty when not given.")
    var shop: String?

    @Property(title: "Date", description: "When the service happened. Leave empty for right now.")
    var date: Date?

    @Property(title: "Notes", description: "What was done or anything else worth keeping, in the person's words, such as \"rotated and balanced\". Leave empty when there's nothing.")
    var notes: String?

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(serviceType.displayName)")
    }

    init() {}
}

@available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
@AppIntent(.tool)
struct LogFillUpToolIntent {
    static let title: LocalizedStringResource = "Log Fill-Up"
    static let description = IntentDescription(
        "Logs a fuel fill-up (gas or diesel) that already happened: the volume, the price per gallon or liter, and optionally the odometer, station and date. For an EV charge, use Log EV Charge instead.",
        searchKeywords: ["gas", "petrol", "diesel", "fill up", "refuel", "pump"]
    )

    @Parameter(title: "Vehicle", description: "The vehicle that was filled up. Leave empty for the vehicle shown on the dashboard.")
    var vehicle: VehicleEntity?

    @Parameter(title: "Fill-Up", description: "The fill-up to log: the volume and price per unit, plus whatever else the person said, such as 11.2 gallons at 3.49 at Costco, odometer 48,210.")
    var fillUp: FuelFillUpDetails

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$fillUp) for \(\.$vehicle)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let intent = LogFuelIntent()
        intent.vehicle = vehicle
        intent.volume = fillUp.volume
        intent.pricePerUnit = fillUp.pricePerUnit
        intent.isFullTank = fillUp.isFullTank ?? true
        intent.odometer = fillUp.odometer
        intent.location = fillUp.station
        intent.date = fillUp.date
        intent.notes = fillUp.notes
        return try await intent.perform()
    }
}

@available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
@AppIntent(.tool)
struct LogChargeToolIntent {
    static let title: LocalizedStringResource = "Log EV Charge"
    static let description = IntentDescription(
        "Logs a finished EV charging session for a plug-in vehicle: the energy in kWh, the price per kWh, and optionally the charger, battery levels, duration and station. To start or stop timing a session that's happening now, use Start or Stop Charging instead.",
        searchKeywords: ["EV", "electric", "plug in", "kWh", "charger", "supercharger"]
    )

    @Parameter(title: "Vehicle", description: "The plug-in vehicle that charged. Leave empty for the vehicle shown on the dashboard.")
    var vehicle: VehicleEntity?

    @Parameter(title: "Charge", description: "The charge to log: the energy and price per kWh, plus whatever else the person said, such as 42 kWh at 0.18 on a DC fast charger, 20% to 80% in 35 minutes.")
    var charge: ChargeDetails

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$charge) for \(\.$vehicle)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let intent = LogChargeIntent()
        intent.vehicle = vehicle
        intent.energy = charge.energy
        intent.pricePerKWh = charge.pricePerKWh
        intent.chargerType = charge.charger?.chargerType
        intent.startSoC = charge.startPercent
        intent.endSoC = charge.endPercent
        intent.durationMinutes = charge.durationMinutes
        intent.sessionFee = charge.sessionFee
        intent.odometer = charge.odometer
        intent.location = charge.station
        intent.date = charge.date
        intent.notes = charge.notes
        return try await intent.perform()
    }
}

@available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
@AppIntent(.tool)
struct LogServiceToolIntent {
    static let title: LocalizedStringResource = "Log Service Visit"
    static let description = IntentDescription(
        "Logs maintenance or a repair that already happened, such as an oil change, tire rotation or brake job, with its cost and odometer reading. Logging a service also restarts the matching maintenance schedule.",
        searchKeywords: ["oil change", "maintenance", "repair", "mechanic", "tires", "brakes"]
    )

    @Parameter(title: "Vehicle", description: "The vehicle that was serviced. Leave empty for the vehicle shown on the dashboard.")
    var vehicle: VehicleEntity?

    @Parameter(title: "Service", description: "The service to log: the type, total cost and odometer reading, plus the shop or notes if the person gave them, such as an oil change for 89.99 at 48,210 miles.")
    var service: ServiceVisitDetails

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$service) for \(\.$vehicle)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let intent = LogServiceIntent()
        intent.vehicle = vehicle
        intent.type = service.serviceType
        intent.cost = service.cost
        intent.odometer = service.odometer
        intent.location = service.shop
        intent.date = service.date
        intent.notes = service.notes
        return try await intent.perform()
    }
}

@available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
@AppIntent(.tool)
struct ChargingSessionToolIntent {
    static let title: LocalizedStringResource = "Start or Stop Charging"
    static let description = IntentDescription(
        "Starts or stops timing a charging session that's happening now, for a plug-in vehicle. While charging, a Live Activity shows the elapsed time and estimated energy; stopping opens the charge ready to log. For a charge that already finished, use Log EV Charge instead.",
        searchKeywords: ["plug in", "unplug", "start charging", "stop charging", "Live Activity"]
    )
    static let openAppWhenRun = true

    @Parameter(title: "Action", description: "Start a new charging session, or stop the one that's running.")
    var action: ChargingAction

    @Parameter(title: "Vehicle", description: "The plug-in vehicle that's charging. Leave empty for the vehicle shown on the dashboard. Only used when starting.")
    var vehicle: VehicleEntity?

    @Parameter(title: "Charger", description: "Where the car is charging: at home, a public charger or a DC fast charger. Only used when starting.", default: .home)
    var charger: ChargerKind

    @Parameter(title: "Power (kW)", description: "Charger power in kilowatts, such as 11 or 150, used to estimate the energy added. Leave empty to use the charger's typical power. Only used when starting.")
    var powerKW: Double?

    @Parameter(title: "Starting Charge (%)", description: "Battery level when plugged in, in percent from 0 to 100, such as 20. Only used when starting.")
    var startSoC: Double?

    static var parameterSummary: some ParameterSummary {
        Switch(\.$action) {
            Case(.start) {
                Summary("\(\.$action) charging \(\.$vehicle)") {
                    \.$charger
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
        let intent = ChargingSessionIntent()
        intent.action = action
        intent.vehicle = vehicle
        intent.chargerType = charger.chargerType
        intent.powerKW = powerKW
        intent.startSoC = startSoC
        return try await intent.perform()
    }
}
