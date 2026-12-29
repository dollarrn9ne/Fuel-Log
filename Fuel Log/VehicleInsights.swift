//
//  VehicleInsights.swift
//  Fuel Log
//
//  Period windows and spend/status summaries shared by the Siri intents, the
//  on-device assistant and their snippet cards, so every surface answers
//  "how much did I spend" with the same numbers the dashboard shows.
//

import Foundation
import AppIntents
import FuelLogShared

/// A date window someone can ask about ("last month", "this year"). Raw
/// values are a stored contract for saved shortcuts - append, never rename.
enum ReportPeriod: String, AppEnum, CaseIterable {
    case thisMonth
    case lastMonth
    case last30Days
    case thisYear
    case lastYear
    case allTime

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Period"
    static let caseDisplayRepresentations: [ReportPeriod: DisplayRepresentation] = [
        .thisMonth: "This Month",
        .lastMonth: "Last Month",
        .last30Days: "Last 30 Days",
        .thisYear: "This Year",
        .lastYear: "Last Year",
        .allTime: "All Time"
    ]

    /// The window in local time, or nil for everything ever logged. `end` is
    /// exclusive (see `contains`).
    func dateInterval(now: Date = .now, calendar: Calendar = .current) -> DateInterval? {
        switch self {
        case .allTime:
            return nil
        case .thisMonth:
            return calendar.dateInterval(of: .month, for: now)
        case .lastMonth:
            guard let previous = calendar.date(byAdding: .month, value: -1, to: now) else { return nil }
            return calendar.dateInterval(of: .month, for: previous)
        case .last30Days:
            guard let start = calendar.date(byAdding: .day, value: -30, to: calendar.startOfDay(for: now)) else { return nil }
            return DateInterval(start: start, end: now)
        case .thisYear:
            return calendar.dateInterval(of: .year, for: now)
        case .lastYear:
            guard let previous = calendar.date(byAdding: .year, value: -1, to: now) else { return nil }
            return calendar.dateInterval(of: .year, for: previous)
        }
    }

    /// Title for a card header ("Last Month").
    var displayName: String {
        switch self {
        case .thisMonth: return String(localized: "This Month")
        case .lastMonth: return String(localized: "Last Month")
        case .last30Days: return String(localized: "Last 30 Days")
        case .thisYear: return String(localized: "This Year")
        case .lastYear: return String(localized: "Last Year")
        case .allTime: return String(localized: "All Time")
        }
    }

    /// Spoken form that slots into a sentence: "You spent $80 on fuel
    /// *in November*." Names the actual month/year so Siri's answer is
    /// unambiguous when replayed later.
    func spokenPhrase(now: Date = .now, calendar: Calendar = .current) -> String {
        switch self {
        case .thisMonth: return String(localized: "this month")
        case .lastMonth:
            let previous = calendar.date(byAdding: .month, value: -1, to: now) ?? now
            return String(localized: "in \(previous.formatted(.dateTime.month(.wide)))")
        case .last30Days: return String(localized: "in the last 30 days")
        case .thisYear: return String(localized: "this year")
        case .lastYear:
            let previous = calendar.date(byAdding: .year, value: -1, to: now) ?? now
            return String(localized: "in \(previous.formatted(.dateTime.year()))")
        case .allTime: return String(localized: "overall")
        }
    }
}

extension Calendar {
    /// This calendar, or its January-December counterpart when the device uses
    /// another one (Islamic, Buddhist...). For month and year numbers that are
    /// stored or typed; what is shown as "this month" keeps the device's own.
    nonisolated var westernMonths: Calendar {
        guard identifier != .gregorian else { return self }
        var western = Calendar(identifier: .gregorian)
        western.timeZone = timeZone
        western.locale = locale
        return western
    }
}

/// A resolved window plus a label for tool output and cards. A named month
/// or year in the question beats the named period: "in November" means that
/// month (this year, or last year if November is still ahead), "in 2025"
/// means that whole year.
struct ReportWindow: Equatable {
    let interval: DateInterval?
    let label: String

    static func resolve(period: ReportPeriod, month: Int, year: Int, now: Date = .now, calendar: Calendar = .current) -> ReportWindow {
        // A month or year named in a question ("in November", "in 2025") is a
        // Western one, also on a device whose own calendar isn't.
        let deviceCalendar = calendar
        let calendar = calendar.westernMonths
        let currentYear = calendar.component(.year, from: now)
        let currentMonth = calendar.component(.month, from: now)
        if (1...12).contains(month) {
            var resolvedYear = year > 0 ? year : currentYear
            if year <= 0 && month > currentMonth { resolvedYear -= 1 }
            var components = DateComponents()
            components.year = resolvedYear; components.month = month; components.day = 1
            if let start = calendar.date(from: components), let interval = calendar.dateInterval(of: .month, for: start) {
                return ReportWindow(interval: interval, label: start.formatted(Date.FormatStyle(calendar: calendar).month(.wide).year()))
            }
        }
        if year > 0 {
            var components = DateComponents()
            components.year = year; components.month = 1; components.day = 1
            if let start = calendar.date(from: components), let interval = calendar.dateInterval(of: .year, for: start) {
                return ReportWindow(interval: interval, label: String(year))
            }
        }
        return ReportWindow(interval: period.dateInterval(now: now, calendar: deviceCalendar), label: period.displayName)
    }
}

extension DateInterval {
    /// Half-open containment: `start <= date < end`. `DateInterval.contains`
    /// includes the end instant, which would count midnight on the 1st twice.
    nonisolated func containsExclusive(_ date: Date) -> Bool { date >= start && date < end }
}

/// Fuel and charging spend for one vehicle over a window. Charges (kWh
/// fill-ups) are kept apart from liquid fuel so a plug-in's answer can say
/// how much went to each.
struct FuelSpendSummary: Equatable {
    let fuelCost: Double
    let chargeCost: Double
    let fuelVolume: Double
    let energyKWh: Double
    let fillUpCount: Int
    let chargeCount: Int

    var totalCost: Double { fuelCost + chargeCost }
    var entryCount: Int { fillUpCount + chargeCount }

    init(vehicle: Vehicle, interval: DateInterval?) {
        let entries = (vehicle.fillUps ?? []).filter { entry in
            guard let interval else { return true }
            return interval.containsExclusive(entry.date)
        }
        var fuelCost = 0.0, chargeCost = 0.0, fuelVolume = 0.0, energy = 0.0
        var fillUps = 0, charges = 0
        for entry in entries {
            if entry.unit == .kwh {
                chargeCost += entry.totalCost; energy += entry.volume; charges += 1
            } else {
                fuelCost += entry.totalCost; fuelVolume += entry.volume; fillUps += 1
            }
        }
        self.fuelCost = fuelCost; self.chargeCost = chargeCost
        self.fuelVolume = fuelVolume; self.energyKWh = energy
        self.fillUpCount = fillUps; self.chargeCount = charges
    }
}

/// One-line facts about a vehicle, phrased for Siri and the assistant.
enum VehicleFacts {
    /// Most recent fill-up or charge, by date.
    static func lastEntry(for vehicle: Vehicle) -> FillUp? {
        (vehicle.fillUps ?? []).max { $0.date < $1.date }
    }

    static func odometerText(for vehicle: Vehicle) -> String? {
        guard let odometer = vehicle.lastOdometer else { return nil }
        return "\(Int(odometer).formatted()) \(vehicle.odometerUnit.displayName.lowercased())"
    }

    static func efficiencyText(for vehicle: Vehicle) -> String? {
        guard let value = vehicle.averageEfficiency else { return nil }
        return "\(value.formatted(.number.precision(.fractionLength(1)))) \(vehicle.efficiencyUnit.displayName)"
    }

    /// "Oil Change is due now." / "Oil Change is due in 1,200 miles." /
    /// "Oil Change is due by 3 Feb 2027." / "No maintenance is due."
    static func maintenanceSentence(for vehicle: Vehicle, now: Date = .now) -> String {
        guard let status = vehicle.soonestMaintenance else {
            return String(localized: "No maintenance schedule is set up.")
        }
        let name = status.schedule.name
        if status.isDue { return String(localized: "\(name) is due now.") }
        if let remaining = status.remainingDistance, remaining > 0 {
            let distance = "\(Int(remaining).formatted()) \(vehicle.odometerUnit.displayName.lowercased())"
            return String(localized: "\(name) is due in \(distance).")
        }
        if let dueDate = status.dueDate {
            return String(localized: "\(name) is due by \(dueDate.formatted(date: .abbreviated, time: .omitted)).")
        }
        return String(localized: "No maintenance is due.")
    }

    static func currency(_ value: Double, for vehicle: Vehicle) -> String {
        value.formatted(.currency(code: vehicle.currencyRaw))
    }

    static func volume(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)))
    }
}
