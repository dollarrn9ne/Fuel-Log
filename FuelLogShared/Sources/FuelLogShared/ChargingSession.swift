import Foundation
#if canImport(ActivityKit)
import ActivityKit
#endif

// MARK: - Charging session

/// An EV charging session in progress (or just finished). Stored in the App
/// Group so the app, its intents and the widget extension all see the same
/// record, and carried as the static part of the charging Live Activity.
public struct ChargingSession: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var vehicleID: UUID
    public var vehicleName: String
    public var currencyRaw: String
    public var chargerTypeRaw: String
    public var startDate: Date
    public var endDate: Date?
    /// Charger power in kW when known; drives every estimate below.
    public var powerKW: Double?
    /// Battery state of charge (0-100) when plugged in.
    public var startSoC: Double?
    public var batteryCapacityKWh: Double?
    /// Fixed price per kWh, or nil when a home rate plan prices the session.
    public var pricePerKWh: Double?
    public var ratePlanName: String?

    public init(id: UUID = UUID(), vehicleID: UUID, vehicleName: String, currencyRaw: String, chargerTypeRaw: String, startDate: Date = .now, endDate: Date? = nil, powerKW: Double? = nil, startSoC: Double? = nil, batteryCapacityKWh: Double? = nil, pricePerKWh: Double? = nil, ratePlanName: String? = nil) {
        self.id = id; self.vehicleID = vehicleID; self.vehicleName = vehicleName; self.currencyRaw = currencyRaw
        self.chargerTypeRaw = chargerTypeRaw; self.startDate = startDate; self.endDate = endDate
        self.powerKW = powerKW; self.startSoC = startSoC; self.batteryCapacityKWh = batteryCapacityKWh
        self.pricePerKWh = pricePerKWh; self.ratePlanName = ratePlanName
    }

    public var chargerType: ChargerType? { ChargerType(rawValue: chargerTypeRaw) }
    public var isActive: Bool { endDate == nil }

    public func estimate(at date: Date = .now) -> ChargingEstimate { ChargingEstimate(session: self, at: date) }
}

/// What the session has probably delivered so far, from the charger's power
/// and the time elapsed. Estimates only: the person corrects the kWh when
/// logging the charge.
public struct ChargingEstimate: Equatable, Sendable {
    public let elapsedMinutes: Int
    /// Energy added so far; nil when the charger power is unknown. Stops
    /// growing once the battery would be full.
    public let kWh: Double?
    /// Battery level now (0-100); needs the starting level and the capacity.
    public let stateOfCharge: Double?
    /// kWh × fixed price; nil when there is no fixed price (rate plans are
    /// priced by the app, which knows the plan).
    public let cost: Double?
    /// When the battery reaches 100% at this power, or nil when unknown.
    public let fullDate: Date?

    public init(session: ChargingSession, at date: Date = .now) {
        let seconds = max(0, (session.endDate ?? date).timeIntervalSince(session.startDate))
        elapsedMinutes = Int(seconds / 60)
        let full = ChargingEstimate.fullDate(for: session)
        fullDate = full
        if let power = session.powerKW, power > 0 {
            let chargingSeconds = full.map { min(seconds, max(0, $0.timeIntervalSince(session.startDate))) } ?? seconds
            kWh = (power * chargingSeconds / 3600 * 100).rounded() / 100
        } else {
            kWh = nil
        }
        if let kWh, let start = session.startSoC, let capacity = session.batteryCapacityKWh, capacity > 0 {
            stateOfCharge = min(100, start + kWh / capacity * 100)
        } else {
            stateOfCharge = nil
        }
        if let kWh, let price = session.pricePerKWh {
            cost = kWh * price
        } else {
            cost = nil
        }
    }

    public static func fullDate(for session: ChargingSession) -> Date? {
        guard let power = session.powerKW, power > 0,
              let start = session.startSoC, start < 100,
              let capacity = session.batteryCapacityKWh, capacity > 0 else { return nil }
        let hours = capacity * (100 - start) / 100 / power
        return session.startDate.addingTimeInterval(hours * 3600)
    }
}

// MARK: - Shared storage

/// The one active session and the one finished-but-unlogged session, in the
/// App Group so a Siri "stop charging" or a relaunch can pick them up.
public enum ChargingSessionStore {
    private static let activeKey = "activeChargingSession"
    private static let pendingKey = "pendingChargeLog"

    private static var defaults: UserDefaults? { UserDefaults(suiteName: FuelLogWidgetSnapshot.appGroupIdentifier) }

    public static func loadActive() -> ChargingSession? { load(activeKey) }
    public static func saveActive(_ session: ChargingSession) { save(session, key: activeKey) }
    public static func clearActive() { defaults?.removeObject(forKey: activeKey) }

    public static func loadPending() -> ChargingSession? { load(pendingKey) }
    public static func savePending(_ session: ChargingSession) { save(session, key: pendingKey) }
    public static func clearPending() { defaults?.removeObject(forKey: pendingKey) }

    private static func load(_ key: String) -> ChargingSession? {
        guard let data = defaults?.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(ChargingSession.self, from: data)
    }

    private static func save(_ session: ChargingSession, key: String) {
        guard let data = try? JSONEncoder().encode(session) else { return }
        defaults?.set(data, forKey: key)
    }
}

// MARK: - Live Activity

#if canImport(ActivityKit)
/// Lock Screen / Dynamic Island activity for a charging session. The session
/// itself is the static part; the estimates are refreshed by the app.
public struct ChargingSessionAttributes: ActivityAttributes {
    public var session: ChargingSession

    public struct ContentState: Codable, Hashable {
        public var estimatedKWh: Double?
        public var estimatedCost: Double?
        public var estimatedSoC: Double?
        public var isFinished: Bool

        public init(estimatedKWh: Double?, estimatedCost: Double?, estimatedSoC: Double?, isFinished: Bool) {
            self.estimatedKWh = estimatedKWh; self.estimatedCost = estimatedCost
            self.estimatedSoC = estimatedSoC; self.isFinished = isFinished
        }
    }

    public init(session: ChargingSession) { self.session = session }

    /// Deep link the activity opens: the app finishes the session and shows
    /// the Add Charge form prefilled.
    public static let finishURL = URL(string: "fuellog://finishCharging")!
}
#endif
