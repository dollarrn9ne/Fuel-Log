//
//  WatchChargingStore.swift
//  Fuel Log Watch Watch App
//
//  The watch's own charging session, in the same format the iPhone uses.
//  It lives on the watch (the phone's app group isn't reachable), so a
//  session started on the wrist is finished and logged on the wrist.
//

import Foundation
import Observation
import UserNotifications
import WidgetKit
import FuelLogShared

@MainActor
@Observable
final class WatchChargingStore {
    static let shared = WatchChargingStore()

    /// Running now, or nil.
    private(set) var active: ChargingSession?
    /// Finished but not logged yet.
    private(set) var pending: ChargingSession?

    private init() {
        active = ChargingSessionStore.loadActive()
        pending = ChargingSessionStore.loadPending()
    }

    func isCharging(_ vehicle: Vehicle) -> Bool { active?.vehicleID == vehicle.id }
    func hasPending(_ vehicle: Vehicle) -> Bool { pending?.vehicleID == vehicle.id }

    func start(vehicle: Vehicle, chargerType: ChargerType, powerKW: Double, startSoC: Double?, pricePerKWh: Double?) {
        let session = ChargingSession(
            vehicleID: vehicle.id,
            vehicleName: vehicle.name,
            currencyRaw: vehicle.currencyRaw,
            chargerTypeRaw: chargerType.rawValue,
            powerKW: powerKW,
            startSoC: startSoC,
            batteryCapacityKWh: Self.batteryCapacity(of: vehicle),
            pricePerKWh: pricePerKWh
        )
        ChargingSessionStore.saveActive(session)
        active = session
        scheduleFullNotification(for: session)
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Ends the session and keeps it for logging.
    @discardableResult
    func finish(at date: Date = .now) -> ChargingSession? {
        guard var session = active else { return nil }
        session.endDate = date
        cancelNotification(for: session)
        ChargingSessionStore.clearActive()
        active = nil
        ChargingSessionStore.savePending(session)
        pending = session
        WidgetCenter.shared.reloadAllTimelines()
        return session
    }

    /// Stops the session without logging anything.
    func cancel() {
        if let active { cancelNotification(for: active) }
        ChargingSessionStore.clearActive()
        active = nil
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// The finished session was logged or discarded.
    func clearPending() {
        ChargingSessionStore.clearPending()
        pending = nil
    }

    /// The battery size the estimates use: the EV's battery, else (for an
    /// EV with only a tank figure) that, matching the iPhone.
    static func batteryCapacity(of vehicle: Vehicle) -> Double? {
        vehicle.batteryCapacity ?? (vehicle.fuelType == .electric ? vehicle.tankCapacity : nil)
    }

    /// Typical power per charger type, the same starting values as the iPhone.
    static func typicalPowerKW(for type: ChargerType) -> Double {
        switch type {
        case .home: return 7.2
        case .publicLevel2: return 11
        case .dcFast: return 50
        }
    }

    // MARK: - "Should be full" alert

    private static func notificationID(for session: ChargingSession) -> String {
        "watchChargingFull-\(session.id.uuidString)"
    }

    private func scheduleFullNotification(for session: ChargingSession) {
        guard let full = ChargingEstimate.fullDate(for: session) else { return }
        let seconds = full.timeIntervalSinceNow
        guard seconds > 60 else { return }
        Task {
            let center = UNUserNotificationCenter.current()
            let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = session.vehicleName
            content.body = String(localized: "Should be fully charged now.")
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: Self.notificationID(for: session), content: content, trigger: trigger))
        }
    }

    private func cancelNotification(for session: ChargingSession) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.notificationID(for: session)])
    }
}
