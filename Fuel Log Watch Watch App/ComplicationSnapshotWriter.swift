//
//  ComplicationSnapshotWriter.swift
//  Fuel Log Watch Watch App
//
//  Keeps the complications current: after anything in the store changes,
//  writes a small snapshot of the selected vehicle for the widget extension
//  and asks WidgetKit to reload.
//

import Foundation
import CoreData
import WidgetKit
import FuelLogShared

enum ComplicationSnapshotWriter {
    static let selectedVehicleKey = "watchSelectedVehicleID"

    static func update(from context: NSManagedObjectContext) {
        let request = NSFetchRequest<Vehicle>(entityName: "Vehicle")
        request.predicate = NSPredicate(format: "isArchived == NO")
        request.sortDescriptors = [NSSortDescriptor(key: "name", ascending: true)]
        let vehicles = (try? context.fetch(request)) ?? []
        let selectedID = UserDefaults.standard.string(forKey: selectedVehicleKey)
        let vehicle = vehicles.first { $0.id.uuidString == selectedID } ?? vehicles.first
        let snapshot = vehicle.map { makeSnapshot($0) }
        // Skip the reload when nothing visible changed; WidgetKit budgets them.
        var previous = WatchComplicationSnapshot.load()
        previous?.updated = snapshot?.updated ?? .distantPast
        guard previous != snapshot else { return }
        WatchComplicationSnapshot.save(snapshot)
        WidgetCenter.shared.reloadAllTimelines()
    }

    private static func makeSnapshot(_ vehicle: Vehicle) -> WatchComplicationSnapshot {
        let calendar = Calendar.current
        let monthStart = calendar.dateInterval(of: .month, for: .now)?.start ?? .now
        let fuel = (vehicle.fillUps ?? []).filter { $0.date >= monthStart }.map(\.totalCost).reduce(0, +)
        let service = (vehicle.services ?? []).filter { $0.date >= monthStart }.map(\.cost).reduce(0, +)

        // Same segments as the Glance average, so the two agree.
        let segments = vehicle.segmentEfficiencies()
        let recent = (vehicle.fillUps ?? [])
            .sorted { $0.date < $1.date }
            .compactMap { segments[$0.id] }
            .suffix(12)

        let status = vehicle.soonestMaintenance
        return WatchComplicationSnapshot(
            vehicleName: vehicle.name,
            currencyCode: vehicle.currencyRaw,
            isElectric: vehicle.fuelType == .electric,
            efficiency: vehicle.averageEfficiency,
            efficiencyUnit: shortUnit(vehicle.efficiencyUnit),
            recentEfficiencies: Array(recent),
            monthSpend: fuel + service,
            serviceName: status?.schedule.name,
            serviceRemainingDistance: status?.remainingDistance,
            distanceUnit: vehicle.odometerUnit == .miles ? String(localized: "mi") : String(localized: "km"),
            serviceDueDate: status?.dueDate,
            serviceIsDue: status?.isDue ?? false,
            serviceProgress: status.flatMap { MaintenanceView.progress(of: $0) }
        )
    }

    private static func shortUnit(_ unit: EfficiencyUnit) -> String {
        switch unit {
        case .mpgUS, .mpgUK: return String(localized: "MPG")
        default: return unit.displayName
        }
    }
}
