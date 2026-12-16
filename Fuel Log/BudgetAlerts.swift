//
//  BudgetAlerts.swift
//  Fuel Log
//
//  Opt-in local notifications when a fill-up or charge takes a vehicle past
//  nine tenths of a monthly budget, and again when it goes over. Checked
//  whenever the app refreshes its data after a save (the same moment the
//  widget snapshot is rewritten), never in the background, and at most once
//  per stage, per budget, per vehicle, per month. A new month starts clean.
//

import Foundation
import UserNotifications
import FuelLogShared

enum BudgetAlerts {
    static let enabledKey = "budgetAlertsEnabled"
    /// Off until the person turns it on in Settings > Notifications.
    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }

    /// What a budget has reached: 1 = nine tenths gone, 2 = over. Stored per
    /// month so each stage is announced once; the pace-based amber on the
    /// card is deliberately not a notification, it would fire too often.
    static func stage(of progress: BudgetProgress) -> Int {
        if progress.isOver { return 2 }
        if progress.fraction >= 0.9 { return 1 }
        return 0
    }

    static func storageKey(vehicleID: UUID, kind: BudgetKind, now: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month], from: now)
        return "budgetAlert.\(vehicleID.uuidString).\(kind.rawValue).\(parts.year ?? 0)-\(parts.month ?? 0)"
    }

    private struct Pending {
        let vehicleID: UUID
        let name: String
        let currencyCode: String
        let progress: BudgetProgress
        let stage: Int
        let key: String
    }

    /// Posts whatever alerts are newly due for `vehicles`. Cheap when nothing
    /// changed, so callers can run it after every save.
    static func check(vehicles: [Vehicle], now: Date = .now, calendar: Calendar = .current) {
        guard isEnabled else { return }
        let defaults = UserDefaults.standard
        var pending: [Pending] = []
        for vehicle in vehicles where !vehicle.isArchived {
            for progress in vehicle.budgetProgresses(now: now, calendar: calendar) {
                let reached = stage(of: progress)
                let key = storageKey(vehicleID: vehicle.id, kind: progress.kind, now: now, calendar: calendar)
                guard reached > defaults.integer(forKey: key) else { continue }
                pending.append(Pending(vehicleID: vehicle.id, name: vehicle.name, currencyCode: vehicle.currencyRaw, progress: progress, stage: reached, key: key))
            }
        }
        guard !pending.isEmpty else { return }
        Task { await post(pending) }
    }

    private static func post(_ pending: [Pending]) async {
        // Marked only once we know a notification can go out, so turning the
        // permission on later still gets this month's alert.
        guard await SharedActivityNotifier.ensureAuthorized() else { return }
        let center = UNUserNotificationCenter.current()
        for item in pending {
            UserDefaults.standard.set(item.stage, forKey: item.key)
            let content = UNMutableNotificationContent()
            content.title = item.name
            content.body = body(for: item.progress, currencyCode: item.currencyCode)
            content.sound = .default
            content.threadIdentifier = "budget-\(item.vehicleID.uuidString)"
            let identifier = "budget-\(item.vehicleID.uuidString)-\(item.progress.kind.rawValue)-\(item.stage)-\(item.key)"
            try? await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: nil))
        }
    }

    static func body(for progress: BudgetProgress, currencyCode: String) -> String {
        let spent = progress.spent.formatted(.currency(code: currencyCode))
        let target = progress.budget.formatted(.currency(code: currencyCode))
        let difference = abs(progress.remaining).formatted(.currency(code: currencyCode))
        switch (progress.kind, progress.isOver) {
        case (.fuel, false):
            return String(localized: "Close to the monthly fuel budget: \(spent) of \(target) spent, \(difference) left.")
        case (.fuel, true):
            return String(localized: "Over the monthly fuel budget: \(spent) of \(target) spent, \(difference) over.")
        case (.charging, false):
            return String(localized: "Close to the monthly charging budget: \(spent) of \(target) spent, \(difference) left.")
        case (.charging, true):
            return String(localized: "Over the monthly charging budget: \(spent) of \(target) spent, \(difference) over.")
        }
    }
}
