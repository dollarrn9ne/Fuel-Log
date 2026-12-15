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
