import Foundation

/// What the Apple Watch complications show, written by the watch app after
/// anything changes and read by its widget extension. Kept separate from
/// `FuelLogWidgetSnapshot` because it lives in the watch's own app group
/// container and carries a few watch-only fields (the service's name, its
/// progress, a short efficiency unit).
public struct WatchComplicationSnapshot: Codable, Equatable, Sendable {
    public var vehicleName: String
    public var currencyCode: String
    public var isElectric: Bool
    /// Average efficiency in the vehicle's unit; nil until two full tanks.
    public var efficiency: Double?
    /// "MPG", "L/100 km", "mi/kWh"...
    public var efficiencyUnit: String
    /// Recent per-tank values, oldest first, for the gauge's range.
    public var recentEfficiencies: [Double]
    public var monthSpend: Double
    public var serviceName: String?
    public var serviceRemainingDistance: Double?
    /// "mi" or "km".
    public var distanceUnit: String
    public var serviceDueDate: Date?
    public var serviceIsDue: Bool
    /// Share of the service interval used, 0...1.
    public var serviceProgress: Double?
    public var updated: Date

    public init(vehicleName: String, currencyCode: String, isElectric: Bool, efficiency: Double?, efficiencyUnit: String, recentEfficiencies: [Double], monthSpend: Double, serviceName: String?, serviceRemainingDistance: Double?, distanceUnit: String, serviceDueDate: Date?, serviceIsDue: Bool, serviceProgress: Double?, updated: Date = .now) {
        self.vehicleName = vehicleName; self.currencyCode = currencyCode; self.isElectric = isElectric
        self.efficiency = efficiency; self.efficiencyUnit = efficiencyUnit; self.recentEfficiencies = recentEfficiencies
        self.monthSpend = monthSpend; self.serviceName = serviceName; self.serviceRemainingDistance = serviceRemainingDistance
        self.distanceUnit = distanceUnit; self.serviceDueDate = serviceDueDate; self.serviceIsDue = serviceIsDue
        self.serviceProgress = serviceProgress; self.updated = updated
    }

    private static let key = "watchComplicationSnapshot"
    private static var defaults: UserDefaults? { UserDefaults(suiteName: FuelLogWidgetSnapshot.appGroupIdentifier) }

    public static func load() -> WatchComplicationSnapshot? {
        guard let data = defaults?.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(WatchComplicationSnapshot.self, from: data)
    }

    public static func save(_ snapshot: WatchComplicationSnapshot?) {
        guard let snapshot else { defaults?.removeObject(forKey: key); return }
        if let data = try? JSONEncoder().encode(snapshot) { defaults?.set(data, forKey: key) }
    }

    /// The snapshot as it reads at `date`. It is only rewritten when the watch
    /// app runs, so a spend total written in an earlier month is last month's
    /// and reads 0, and a dated service whose day has come reads as due.
    public func current(at date: Date = .now, calendar: Calendar = .current) -> WatchComplicationSnapshot {
        var copy = self
        if updated < date, !calendar.isDate(updated, equalTo: date, toGranularity: .month) {
            copy.monthSpend = 0
        }
        if let due = serviceDueDate, due <= date {
            copy.serviceIsDue = true
        }
        return copy
    }

    /// The short label a circular complication fits: "OIL", "TIRE".
    public var serviceShortName: String? {
        guard let first = serviceName?.split(separator: " ").first else { return nil }
        return String(first.prefix(4)).uppercased()
    }
}
