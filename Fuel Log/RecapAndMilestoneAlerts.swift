//
//  RecapAndMilestoneAlerts.swift
//  Fuel Log
//
//  Two opt-in local notifications: a recap on the 1st of the month, and
//  milestones reached while nobody was looking (Siri, a widget, CarPlay,
//  someone who shares the car, the car's birthday). Nothing here nags:
//  no reminders to log, no "almost there".
//

import UIKit
import UserNotifications
import FuelLogShared

// MARK: - Where a tapped notification leads

/// Set by the app delegate, picked up by the dashboard once it is on screen
/// and nothing else is open over it.
@MainActor @Observable
final class NotificationRoute {
    static let shared = NotificationRoute()

    enum Destination: Equatable {
        case monthlyReport(vehicle: UUID, month: Date)
        case yearInReview(vehicle: UUID, year: Date)
        case milestones(vehicle: UUID)

        var vehicle: UUID {
            switch self {
            case .monthlyReport(let vehicle, _), .yearInReview(let vehicle, _), .milestones(let vehicle): vehicle
            }
        }
    }

    var pending: Destination?

    // What travels in a notification. Keys and values are stored in
    // notifications already scheduled: add, never rename.
    private nonisolated static let kindKey = "open", vehicleKey = "vehicle", dateKey = "date"

    nonisolated static func userInfo(_ destination: Destination) -> [String: Any] {
        switch destination {
        case .monthlyReport(let vehicle, let month): [kindKey: "month", vehicleKey: vehicle.uuidString, dateKey: month.timeIntervalSince1970]
        case .yearInReview(let vehicle, let year): [kindKey: "year", vehicleKey: vehicle.uuidString, dateKey: year.timeIntervalSince1970]
        case .milestones(let vehicle): [kindKey: "milestones", vehicleKey: vehicle.uuidString]
        }
    }

    nonisolated static func destination(from info: [AnyHashable: Any]) -> Destination? {
        guard let vehicle = (info[vehicleKey] as? String).flatMap(UUID.init(uuidString:)) else { return nil }
        let date = (info[dateKey] as? Double).map(Date.init(timeIntervalSince1970:))
        switch info[kindKey] as? String {
        case "month": return date.map { .monthlyReport(vehicle: vehicle, month: $0) }
        case "year": return date.map { .yearInReview(vehicle: vehicle, year: $0) }
        case "milestones": return .milestones(vehicle: vehicle)
        default: return nil
        }
    }
}

// MARK: - Monthly recap

@MainActor
enum RecapAlerts {
    static let enabledKey = "monthlyRecapEnabled"
    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }
    static let identifier = "monthlyRecap"

    struct Plan: Equatable {
        let fireDate: Date
        let destination: NotificationRoute.Destination
        var isYear: Bool { if case .yearInReview = destination { true } else { false } }
    }

    /// The next recap: 9 AM on the 1st, about the month that ends the day
    /// before, and only if something was logged in it. January's is the whole
    /// year instead. Nothing is said about amounts: this is scheduled ahead,
    /// and a log added on another device since would make them wrong.
    static func plan(vehicles: [Vehicle], selected: UUID? = nil, now: Date = .now, calendar: Calendar = .current) -> Plan? {
        guard let thisMonth = calendar.dateInterval(of: .month, for: now) else { return nil }
        func nineAM(_ day: Date) -> Date? { calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day) }
        // Early on the 1st itself, last month's is still to come.
        let first = nineAM(thisMonth.start).flatMap { $0 > now ? $0 : nil } ?? nineAM(thisMonth.end)
        guard let fireDate = first, let monthBefore = calendar.date(byAdding: .month, value: -1, to: fireDate),
              let month = calendar.dateInterval(of: .month, for: monthBefore) else { return nil }
        let isYear = calendar.component(.month, from: fireDate) == 1
        guard let period = isYear ? calendar.dateInterval(of: .year, for: monthBefore) : month else { return nil }

        // The car it opens: the selected one if it was used, else the busiest.
        let counts = vehicles.filter { !$0.isArchived }.map { vehicle in
            (vehicle, (vehicle.fillUps ?? []).filter { period.containsExclusive($0.date) }.count
                + (ServiceLogging.isEnabled ? (vehicle.services ?? []).filter { period.containsExclusive($0.date) }.count : 0))
        }.filter { $0.1 > 0 }
        guard let car = counts.first(where: { $0.0.id == selected })?.0 ?? counts.max(by: { ($0.1, $1.0.name) < ($1.1, $0.0.name) })?.0 else { return nil }
        return Plan(fireDate: fireDate, destination: isYear ? .yearInReview(vehicle: car.id, year: period.start) : .monthlyReport(vehicle: car.id, month: month.start))
    }

    static func refresh(vehicles: [Vehicle], now: Date = .now, calendar: Calendar = .current) {
        let center = UNUserNotificationCenter.current()
        let selected = UserDefaults.standard.string(forKey: "lastSelectedVehicleID").flatMap(UUID.init(uuidString:))
        guard isEnabled, let plan = plan(vehicles: vehicles, selected: selected, now: now, calendar: calendar) else {
            center.removePendingNotificationRequests(withIdentifiers: [identifier])
            return
        }
        let content = UNMutableNotificationContent()
        switch plan.destination {
        case .yearInReview(_, let year):
            content.title = year.formatted(.dateTime.year())
            content.body = String(localized: "Your year in review is ready.")
        case .monthlyReport(_, let month):
            content.title = month.formatted(.dateTime.month(.wide).year())
            content.body = String(localized: "Your monthly recap is ready.")
        case .milestones: return
        }
        content.sound = .default
        content.userInfo = NotificationRoute.userInfo(plan.destination)
        let when = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: plan.fireDate)
        // Same identifier, so this replaces the one scheduled before.
        center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)))
        #if DEBUG
        debugPost(content, plan.destination.vehicle)
        #endif
    }

    #if DEBUG
    /// `-DebugNotify month` (or `year`, `milestones`): the real thing ten
    /// seconds after the app is left, to see the banner and tap it.
    private static func debugPost(_ original: UNMutableNotificationContent, _ vehicle: UUID) {
        guard let kind = UserDefaults.standard.string(forKey: "DebugNotify"),
              let content = original.mutableCopy() as? UNMutableNotificationContent else { return }
        let calendar = Calendar.current
        let destination: NotificationRoute.Destination = switch kind {
        case "year": .yearInReview(vehicle: vehicle, year: calendar.dateInterval(of: .year, for: .now)!.start)
        case "milestones": .milestones(vehicle: vehicle)
        default: .monthlyReport(vehicle: vehicle, month: calendar.dateInterval(of: .month, for: .now)!.start)
        }
        content.userInfo = NotificationRoute.userInfo(destination)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "debug", content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: 10, repeats: false)))
    }
    #endif
}

// MARK: - Milestones nobody saw

@MainActor
enum MilestoneAlerts {
    static let enabledKey = "milestoneAlertsEnabled"
    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) && Milestones.isEnabled }

    /// Older than this it is history arriving late (an import, a backup).
    private static let recent: TimeInterval = 7 * 24 * 60 * 60
    /// More at once become a single notification.
    static let mostAtOnce = 3

    static func notifiedKey(_ vehicle: Vehicle) -> String { "milestonesNotified.\(vehicle.id.uuidString)" }
    static func birthdayIdentifier(_ id: UUID) -> String { "milestoneBirthday_\(id.uuidString)" }

    /// What to announce now, given the milestones not shown yet. Marks all of
    /// them as dealt with: with the app open they land on screen or wait on
    /// the dashboard's card, and each is only ever announced once.
    static func takeDue(_ news: [Milestone], for vehicle: Vehicle, isWatching: Bool, now: Date = .now, defaults: UserDefaults = .standard) -> [Milestone] {
        let key = notifiedKey(vehicle)
        let done = Set(defaults.stringArray(forKey: key) ?? [])
        let fresh = news.filter { !done.contains($0.id) }
        guard !fresh.isEmpty else { return [] }
        defaults.set(done.union(fresh.map(\.id)).sorted(), forKey: key)
        guard !isWatching else { return [] }
        // The birthday has its own, scheduled for the morning of the day.
        return fresh.filter { $0.kind != .birthday && now.timeIntervalSince($0.reached?.date ?? .distantPast) < recent }
    }

    /// The phone or iPad app is on screen. A car's display doesn't count.
    private static var isWatching: Bool {
        UIApplication.shared.connectedScenes.contains { $0.session.role == .windowApplication && $0.activationState != .background && $0.activationState != .unattached }
    }

    static func refresh(vehicles: [Vehicle], now: Date = .now) {
        let center = UNUserNotificationCenter.current()
        guard isEnabled else { return turnedOff() }
        center.removePendingNotificationRequests(withIdentifiers: vehicles.filter(\.isArchived).map { birthdayIdentifier($0.id) })
        for vehicle in vehicles where !vehicle.isArchived {
            scheduleBirthday(vehicle, now: now)
            // Nothing before Milestones was opened once: those wait on the card.
            guard MilestoneSeen.isIntroduced() else { continue }
            let due = takeDue(MilestoneSeen.new(Milestones.all(for: vehicle, now: now), for: vehicle), for: vehicle, isWatching: isWatching, now: now)
            guard !due.isEmpty else { continue }
            let texts: [(id: String, title: String, body: String)] = due.count > mostAtOnce
                ? [("several", vehicle.name, String(localized: "\(due.count) milestones are waiting"))]
                : due.map { milestone in
                    let wording = MilestoneWording(milestone: milestone, vehicle: vehicle)
                    return (milestone.id, wording.title, "\(vehicle.name): \(wording.detail)")
                }
            for text in texts {
                let content = content(title: text.title, body: text.body, vehicle: vehicle)
                center.add(UNNotificationRequest(identifier: "milestone_\(vehicle.id.uuidString)_\(text.id)", content: content, trigger: nil))
            }
        }
    }

    private static func content(title: String, body: String, vehicle: Vehicle) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.threadIdentifier = "milestones-\(vehicle.id.uuidString)"
        content.userInfo = NotificationRoute.userInfo(.milestones(vehicle: vehicle.id))
        return content
    }

    /// The next round anniversary still ahead, at 9 AM.
    static func nextBirthday(bought: Date, now: Date = .now, calendar: Calendar = .current) -> (years: Int, date: Date)? {
        for years in Milestones.birthdayYears.sorted() {
            if let day = calendar.date(byAdding: .year, value: years, to: bought),
               let morning = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day), morning > now { return (years, morning) }
        }
        return nil
    }

    private static func scheduleBirthday(_ vehicle: Vehicle, now: Date) {
        let center = UNUserNotificationCenter.current(), identifier = birthdayIdentifier(vehicle.id)
        guard let bought = vehicle.purchaseDate, let next = nextBirthday(bought: bought, now: now) else {
            center.removePendingNotificationRequests(withIdentifiers: [identifier])
            return
        }
        let milestone = Milestone(kind: .birthday, value: Double(next.years), variant: String(next.years), reached: .init(date: next.date))
        let wording = MilestoneWording(milestone: milestone, vehicle: vehicle)
        let when = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: next.date)
        center.add(UNNotificationRequest(identifier: identifier, content: content(title: wording.title, body: "\(vehicle.name): \(wording.detail)", vehicle: vehicle),
                                         trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)))
    }

    /// Turned on: what is already waiting on a card isn't news any more.
    static func turnedOn(vehicles: [Vehicle]) {
        for vehicle in vehicles { _ = takeDue(MilestoneSeen.new(Milestones.all(for: vehicle), for: vehicle), for: vehicle, isWatching: true) }
        refresh(vehicles: vehicles)
    }

    static func turnedOff() {
        UNUserNotificationCenter.current().getPendingNotificationRequests { requests in
            let birthdays = requests.map(\.identifier).filter { $0.hasPrefix("milestoneBirthday_") }
            if !birthdays.isEmpty { UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: birthdays) }
        }
    }
}
