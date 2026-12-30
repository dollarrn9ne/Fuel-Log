import Foundation
import CoreData
import WidgetKit
import FuelLogShared

// MARK: - Widget Snapshot Updater

/// Computes a lightweight snapshot of vehicle data and writes it to the shared
/// App Group UserDefaults so widgets can render without touching SwiftData/CloudKit.
enum WidgetSnapshotUpdater {
    static func update(from context: NSManagedObjectContext, lastSelectedVehicleID: String) {
        let vehicles = (try? context.fetch(Vehicle.self)) ?? []
        // Every path that changes a log ends up here (the app, Siri, the App
        // Clip relay), which makes it the one place to notice a budget
        // crossing without any background work.
        BudgetAlerts.check(vehicles: vehicles)
        RecapAlerts.refresh(vehicles: vehicles)
        MilestoneAlerts.refresh(vehicles: vehicles)
        let mapped = vehicles.filter { !$0.isArchived }.map { makeVehicle($0) }
        let selectedID = UUID(uuidString: lastSelectedVehicleID) ?? mapped.first?.id
        let snapshot = FuelLogWidgetSnapshot(lastSelectedVehicleID: selectedID, vehicles: mapped)

        if let suite = UserDefaults(suiteName: FuelLogWidgetSnapshot.appGroupIdentifier),
           let data = try? JSONEncoder().encode(snapshot) {
            suite.set(data, forKey: FuelLogWidgetSnapshot.storeKey)
        }
        WidgetCenter.shared.reloadAllTimelines()
    }

    private static func makeVehicle(_ v: Vehicle) -> FuelLogWidgetVehicle {
        let calendar = Calendar.current
        let now = Date()

        // Average efficiency, in the vehicle's chosen efficiency unit. Delegates
        // to the model so partial fill-ups and unit conversion stay consistent
        // with the in-app value.
        let averageEfficiency: Double? = v.averageEfficiency

        // This month fuel spend
        let monthInterval = calendar.dateInterval(of: .month, for: now)
            ?? DateInterval(start: now, duration: 60 * 60 * 24 * 31)
        let thisMonthSpend = (v.fillUps ?? []).filter { monthInterval.contains($0.date) }.map(\.totalCost).reduce(0, +)
        // Split the same way the budgets are (see BudgetKind).
        let thisMonthFuelSpend = v.fillUpSpend(in: monthInterval, kind: .fuel)
        let thisMonthChargingSpend = v.fillUpSpend(in: monthInterval, kind: .charging)

        // Year-to-date spend (fuel vs. service) and most recent price paid.
        let yearInterval = calendar.dateInterval(of: .year, for: now)
            ?? DateInterval(start: now, duration: 60 * 60 * 24 * 365)
        let thisYearFuelSpend = (v.fillUps ?? []).filter { yearInterval.contains($0.date) }.map(\.totalCost).reduce(0, +)
        let thisYearServiceSpend = (v.services ?? []).filter { yearInterval.contains($0.date) }.map(\.cost).reduce(0, +)
        let latestFill = (v.fillUps ?? []).max(by: FillUp.isEarlier)
        let lastPricePerUnit: Double? = (latestFill?.pricePerUnit(in: v.fuelUnit)).flatMap { $0 > 0 ? $0 : nil }

        // Recent per-segment efficiency values (oldest→newest) for a sparkline,
        // matching the per-point method used in the in-app charts.
        // Same segments as the dashboard average (see Vehicle.segmentEfficiencies).
        let segmentEfficiencies = v.segmentEfficiencies()
        let sortedFills = (v.fillUps ?? []).sorted(by: FillUp.isEarlier)
        let efficiencyPoints: [Double] = sortedFills.compactMap { segmentEfficiencies[$0.id] }
        let recentEfficiencyPoints = Array(efficiencyPoints.suffix(12))

        // Maintenance: the schedule that comes due first (mirrors
        // SmartRemindersManager), measured from its shared baseline. With
        // nothing logged yet there's no baseline; fall back to "now" so
        // nothing reads as due.
        let soonest = v.soonestMaintenance
        let baseline = soonest?.baseline
        let soonestInterval = soonest?.schedule.distanceInterval ?? v.maintenanceInterval
        let soonestMonths = soonest?.schedule.monthInterval.map(Double.init) ?? v.maintenanceIntervalMonths
        let lastServiceOdometer = baseline?.odometer ?? v.lastOdometer ?? 0
        let lastServiceDate = baseline?.date ?? now
        let nextServiceOdometer = lastServiceOdometer + soonestInterval
        let currentOdometer = v.lastOdometer
        let remainingDistance = currentOdometer.map { nextServiceOdometer - $0 }

        let fills = (v.fillUps ?? []).compactMap { f -> (Date, Double)? in
            guard let o = f.odometer else { return nil }
            return (f.date, o)
        }
        let services = (v.services ?? []).map { ($0.date, $0.odometer) }
        let allLogs = (fills + services).sorted { $0.0 < $1.0 }

        var mileagePredictedDate: Date?
        if let first = allLogs.first, let last = allLogs.last, last.0.timeIntervalSince(first.0) > 86400 {
            let days = last.0.timeIntervalSince(first.0) / 86400.0
            let odometerDelta = last.1 - first.1
            if odometerDelta > 0, let remaining = remainingDistance {
                let perDay = odometerDelta / days
                mileagePredictedDate = last.0.addingTimeInterval((remaining / perDay) * 86400)
            }
        }

        let timeBasedDate = calendar.date(byAdding: .month, value: max(1, Int(soonestMonths)), to: lastServiceDate) ?? now
        var maintenanceNextDate = mileagePredictedDate ?? timeBasedDate
        if let predicted = mileagePredictedDate, predicted < timeBasedDate {
            maintenanceNextDate = predicted
        }
        let isMaintenanceDue = (remainingDistance.map { $0 <= 0 } ?? false) || maintenanceNextDate <= now

        return FuelLogWidgetVehicle(
            id: v.id,
            name: v.name,
            make: v.make,
            model: v.model,
            odometerUnitRaw: v.odometerUnitRaw,
            fuelUnitRaw: v.fuelUnitRaw,
            efficiencyUnitRaw: v.efficiencyUnitRaw,
            currencyRaw: v.currencyRaw,
            isElectric: v.fuelType == .electric,
            lastOdometer: v.lastOdometer,
            averageEfficiency: averageEfficiency,
            thisMonthSpend: thisMonthSpend,
            lastFillUpDate: (v.fillUps ?? []).map(\.date).max(),
            // Never "due" while service logging is hidden (see ServiceLogging).
            isMaintenanceDue: ServiceLogging.isEnabled && isMaintenanceDue,
            maintenanceNextDate: maintenanceNextDate,
            maintenanceRemainingDistance: remainingDistance,
            maintenanceInterval: soonestInterval,
            maintenanceIntervalMonths: soonestMonths,
            lastPricePerUnit: lastPricePerUnit,
            thisYearFuelSpend: thisYearFuelSpend,
            thisYearServiceSpend: thisYearServiceSpend,
            recentEfficiencyPoints: recentEfficiencyPoints,
            // Only the budgets the app shows for this fuel type: a stored
            // charging budget outlives a switch from plug-in to petrol.
            monthlyBudget: v.budgetKinds.contains(.fuel) ? v.monthlyBudget : nil,
            monthlyChargingBudget: v.budgetKinds.contains(.charging) ? v.monthlyChargingBudget : nil,
            thisMonthFuelSpend: thisMonthFuelSpend,
            thisMonthChargingSpend: thisMonthChargingSpend,
            canCharge: v.fuelType.canCharge,
            spendMonthStart: monthInterval.start
        )
    }
}
