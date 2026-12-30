import UserNotifications
import FuelLogShared

final class SmartRemindersManager: Sendable {
    static let shared = SmartRemindersManager()
    
    func requestPermission(completion: @escaping @Sendable (Bool) -> Void) {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
            DispatchQueue.main.async { completion(granted) }
        }
    }
    
    /// Clears every pending reminder of a vehicle that is being deleted: its
    /// service, AdBlue and document reminders can't be refreshed once the
    /// vehicle is gone, so they would otherwise still fire.
    func removeReminders(forVehicleID id: UUID) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["maint_\(id.uuidString)", "adblue_\(id.uuidString)", "milestoneBirthday_\(id.uuidString)"])
        let documentPrefix = "doc_\(id.uuidString)_"
        center.getPendingNotificationRequests { requests in
            let stale = requests.map(\.identifier).filter { $0.hasPrefix(documentPrefix) }
            if !stale.isEmpty { center.removePendingNotificationRequests(withIdentifiers: stale) }
        }
    }

    /// Every pending service, AdBlue and document reminder, for all vehicles.
    /// Other notifications (the monthly recap, a car's birthday, a charge
    /// that is about to finish) have their own switches and stay.
    func removeAllReminders() {
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { requests in
            let ours = requests.map(\.identifier).filter(Self.isReminder)
            if !ours.isEmpty { center.removePendingNotificationRequests(withIdentifiers: ours) }
        }
    }

    nonisolated static func isReminder(_ identifier: String) -> Bool {
        ["maint_", "adblue_", "doc_"].contains { identifier.hasPrefix($0) }
    }

    func updateReminders(for vehicle: Vehicle) {
        let center = UNUserNotificationCenter.current()
        let identifier = "maint_\(vehicle.id.uuidString)"
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        updateAdBlueReminder(for: vehicle)
        updateDocumentReminders(for: vehicle)
        
        if vehicle.isArchived { return }
        // Service logging hidden (see ServiceLogging): no maintenance reminder.
        // The pending one was already removed above; AdBlue's is handled by
        // updateAdBlueReminder on its own switch.
        guard ServiceLogging.isEnabled else { return }
        
        // The schedule that comes due first - same baseline as the dashboard
        // banner and the widget (Vehicle.maintenanceStatus). Nothing logged
        // yet: nothing to remind.
        guard let status = vehicle.soonestMaintenance, let baseline = status.baseline else { return }
        let schedule = status.schedule
        let lastServiceOdo = baseline.odometer
        let lastServiceDate = baseline.date

        // ----- Mileage-based due date -----
        // Predict when the driver will hit the distance interval based on
        // their average distance driven per day.
        var mileagePredictedDate: Date?
        if let interval = schedule.distanceInterval, let currentOdo = vehicle.lastOdometer {
            let nextServiceOdo = lastServiceOdo + interval
            let fills = (vehicle.fillUps ?? []).compactMap { f -> (Date, Double)? in
                guard let o = f.odometer else { return nil }
                return (f.date, o)
            }
            let svcs = (vehicle.services ?? []).map { ($0.date, $0.odometer) }
            let allLogs = (fills + svcs).sorted { $0.0 < $1.0 }
            let remainingOdo = nextServiceOdo - currentOdo
            if let first = allLogs.first, let last = allLogs.last, last.0.timeIntervalSince(first.0) > 86400 {
                let days = last.0.timeIntervalSince(first.0) / 86400.0
                let odoDiff = last.1 - first.1
                if odoDiff > 0 {
                    let odoPerDay = odoDiff / days
                    mileagePredictedDate = last.0.addingTimeInterval((remainingOdo / odoPerDay) * 86400)
                }
            }
        }

        // ----- Time-based due date -----
        let timeBasedDate = schedule.monthInterval.flatMap { Calendar.current.date(byAdding: .month, value: max(1, $0), to: lastServiceDate) }

        // Whichever is reached first; a schedule with neither rule can't remind.
        guard var targetDate = [mileagePredictedDate, timeBasedDate].compactMap({ $0 }).min() else { return }

        // If already overdue (either by mileage or time), remind them tomorrow morning
        if targetDate <= Date() {
            targetDate = Date().addingTimeInterval(86400)
        }

        // Cap it at a maximum of 2 years out so we don't schedule unreasonable future alerts
        let maxDate = Calendar.current.date(byAdding: .year, value: 2, to: Date())!
        if targetDate > maxDate { targetDate = maxDate }

        let content = UNMutableNotificationContent()
        content.title = String(localized: "\(vehicle.name) Maintenance")
        let interval = schedule.intervalDescription(odometerUnit: vehicle.odometerUnit).lowercased()
        if !vehicle.fuelType.hasEngineOil && schedule.isPrimary {
            content.body = String(localized: "Your EV is approaching its next scheduled inspection interval. Time to book an appointment!")
        } else {
            content.body = String(localized: "\(schedule.name) is due soon (\(interval), whichever comes first). Based on your recent driving, time to book an appointment!")
        }
        content.sound = .default
        
        let components = Calendar.current.dateComponents([.year, .month, .day], from: targetDate)
        var triggerComponents = DateComponents()
        triggerComponents.year = components.year
        triggerComponents.month = components.month
        triggerComponents.day = components.day
        triggerComponents.hour = 9 // 9 AM
        
        let trigger = UNCalendarNotificationTrigger(dateMatching: triggerComponents, repeats: false)
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
        
        center.add(request)
    }

    // MARK: - Document expiry

    /// When to remind about a document: once when its reminder window opens
    /// (`reminderDays` before the expiry date) and once on the expiry day,
    /// both at 9 AM. Dates already behind `now` are dropped, so an expired
    /// document schedules nothing; the dashboard keeps showing it instead.
    static func documentReminderDates(expiryDate: Date, reminderDays: Int, now: Date = .now, calendar: Calendar = .current) -> [Date] {
        func nineAM(_ date: Date) -> Date? { calendar.date(bySettingHour: 9, minute: 0, second: 0, of: date) }
        var dates: [Date] = []
        if reminderDays > 0,
           let windowStart = calendar.date(byAdding: .day, value: -reminderDays, to: expiryDate),
           let first = nineAM(windowStart), first > now {
            dates.append(first)
        }
        if let onTheDay = nineAM(expiryDate), onTheDay > now {
            dates.append(onTheDay)
        }
        return dates
    }

    /// One notification per reminder date per document. Identifiers carry
    /// the vehicle id, so everything this vehicle had pending is cleared by
    /// prefix first; a document deleted here or on another device therefore
    /// loses its reminders at the next refresh.
    private func updateDocumentReminders(for vehicle: Vehicle) {
        struct Planned: Sendable {
            let identifier: String
            let title: String
            let body: String
            let date: Date
        }
        let center = UNUserNotificationCenter.current()
        let calendar = Calendar.current
        let prefix = "doc_\(vehicle.id.uuidString)_"
        var planned: [Planned] = []
        if !vehicle.isArchived {
            for document in vehicle.documents ?? [] {
                let title = document.title
                for date in Self.documentReminderDates(expiryDate: document.expiryDate, reminderDays: Int(document.reminderDays), calendar: calendar) {
                    let onTheDay = calendar.isDate(date, inSameDayAs: document.expiryDate)
                    let body: String
                    if onTheDay {
                        body = String(localized: "\(title) for \(vehicle.name) expires today.")
                    } else {
                        let days = DocumentStatus.daysBetween(date, document.expiryDate, calendar: calendar)
                        let expiry = document.expiryDate.formatted(date: .abbreviated, time: .omitted)
                        body = String(localized: "\(title) for \(vehicle.name) expires on \(expiry), in \(days) days.")
                    }
                    planned.append(Planned(identifier: prefix + document.id.uuidString + (onTheDay ? "_due" : "_soon"), title: title, body: body, date: date))
                }
            }
        }
        center.getPendingNotificationRequests { requests in
            let stale = requests.map(\.identifier).filter { $0.hasPrefix(prefix) }
            if !stale.isEmpty { center.removePendingNotificationRequests(withIdentifiers: stale) }
            for item in planned {
                let content = UNMutableNotificationContent()
                content.title = item.title
                content.body = item.body
                content.sound = .default
                let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: item.date)
                center.add(UNNotificationRequest(identifier: item.identifier, content: content,
                                                 trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false)))
            }
        }
    }

    // MARK: - AdBlue / DEF refill

    /// When the tank is predicted to reach the "low" mark, or nil when there's
    /// nothing to predict from. Pure so the arithmetic can be checked on its own.
    ///
    /// - Parameters:
    ///   - remainingVolume / capacity / consumptionPer1000: from `AdBlueInsights`
    ///     (volume in the vehicle's fluid unit, use per 1,000 odometer units).
    ///   - distancePerDay: recent average driving, in odometer units.
    ///   - now: `AdBlueInsights` estimates the level as of the latest odometer
    ///     reading, so the countdown to "low" starts from here.
    static func adBlueReminderDate(remainingVolume: Double, capacity: Double, consumptionPer1000: Double, distancePerDay: Double, now: Date = .now, calendar: Calendar = .current) -> Date? {
        guard capacity > 0, consumptionPer1000 > 0, distancePerDay > 0 else { return nil }
        let lowVolume = capacity * AdBlueInsights.lowFraction
        let volumePerDistance = consumptionPer1000 / 1000
        let distanceUntilLow = (remainingVolume - lowVolume) / volumePerDistance
        // Already low (or about to be): nudge tomorrow morning.
        var target = distanceUntilLow <= 0
            ? now.addingTimeInterval(86400)
            : now.addingTimeInterval(distanceUntilLow / distancePerDay * 86400)
        if target <= now { target = now.addingTimeInterval(86400) }
        // Same 2-year ceiling as the maintenance reminder.
        if let maxDate = calendar.date(byAdding: .year, value: 2, to: now), target > maxDate { target = maxDate }
        return target
    }

    /// Schedules one notification for when this vehicle's AdBlue / DEF should be
    /// getting low. Needs a full top-up, a tank size and enough driving history
    /// for `AdBlueInsights` to estimate the level - otherwise it just clears.
    private func updateAdBlueReminder(for vehicle: Vehicle) {
        let center = UNUserNotificationCenter.current()
        let identifier = "adblue_\(vehicle.id.uuidString)"
        center.removePendingNotificationRequests(withIdentifiers: [identifier])

        guard vehicle.usesAdBlue, !vehicle.isArchived else { return }
        let insights = AdBlueInsights(vehicle: vehicle)
        guard let remaining = insights.remainingVolume,
              let capacity = vehicle.adBlueCapacity,
              let rate = insights.consumptionPer1000 else { return }

        // Average distance driven per day across every logged odometer reading.
        let readings = ((vehicle.fillUps ?? []).compactMap { f in f.odometer.map { (f.date, $0) } }
                        + (vehicle.services ?? []).map { ($0.date, $0.odometer) })
            .sorted { $0.0 < $1.0 }
        guard let first = readings.first, let last = readings.last,
              last.0.timeIntervalSince(first.0) > 86400, last.1 > first.1 else { return }
        let perDay = (last.1 - first.1) / (last.0.timeIntervalSince(first.0) / 86400)

        guard let target = Self.adBlueReminderDate(remainingVolume: remaining, capacity: capacity, consumptionPer1000: rate, distancePerDay: perDay) else { return }

        let fluid = AdBlueNaming.name
        let content = UNMutableNotificationContent()
        content.title = String(localized: "\(vehicle.name) \(fluid)")
        content.body = String(localized: "Your \(fluid) is estimated to be running low. Top it up soon so you don't hit a warning or a speed limit.")
        content.sound = .default

        let day = Calendar.current.dateComponents([.year, .month, .day], from: target)
        var trigger = DateComponents()
        trigger.year = day.year
        trigger.month = day.month
        trigger.day = day.day
        trigger.hour = 9 // 9 AM

        center.add(UNNotificationRequest(
            identifier: identifier,
            content: content,
            trigger: UNCalendarNotificationTrigger(dateMatching: trigger, repeats: false)
        ))
    }
}
