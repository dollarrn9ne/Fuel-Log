//
//  WatchDemoData.swift
//  Fuel Log Watch Watch App
//
//  Debug-only sample data for previews and simulator screenshots. Launch with
//  `-WatchDemoData` to use it; it lives in memory and never reaches iCloud.
//

#if DEBUG
import CoreData
import FuelLogShared

enum WatchDemoData {
    static var isRequested: Bool {
        ProcessInfo.processInfo.arguments.contains("-WatchDemoData")
    }

    /// An in-memory store holding two vehicles with a few weeks of logs.
    static func makeContext() -> NSManagedObjectContext {
        // swiftlint:disable:next force_try
        let persistence = try! FuelLogPersistence(mode: .inMemory)
        let context = persistence.viewContext
        let calendar = Calendar.current

        // Two stations around Apple Park; point the simulator at the first with
        // `xcrun simctl location <udid> set 37.3326,-122.0053` to see a match.
        let chevron = GasLocation(name: "Chevron Wolfe Rd", latitude: 37.3326, longitude: -122.0053)
        let costco = GasLocation(name: "Costco Gas", latitude: 37.3498, longitude: -121.9991)
        context.insert(chevron)
        context.insert(costco)

        let prius = Vehicle(name: "Prius Prime 2.0", make: "Toyota", model: "Prius Prime", fuelType: .plugInHybrid)
        context.insert(prius)
        for (index, odometer) in [41_200.0, 41_560, 41_930, 42_300].enumerated() {
            let date = calendar.date(byAdding: .day, value: -9 * (3 - index) - 1, to: .now) ?? .now
            _ = FillUp(date: date, odometer: odometer, volume: 7.1, pricePerUnit: 4.59, vehicle: prius, location: index.isMultiple(of: 2) ? costco : chevron)
        }

        prius.batteryCapacity = 13.6
        prius.maintenanceInterval = 5_000
        prius.maintenanceIntervalMonths = 6
        prius.extraMaintenanceSchedules = [
            MaintenanceSchedule(name: "Tire Rotation", serviceType: .tires, distanceInterval: 7_500, monthInterval: nil),
            MaintenanceSchedule(name: "Inspection", serviceType: .general, distanceInterval: nil, monthInterval: 12)
        ]
        let fourMonthsAgo = calendar.date(byAdding: .month, value: -4, to: .now) ?? .now
        _ = ServiceRecord(date: fourMonthsAgo, odometer: 38_600, type: .oilChange, cost: 79, vehicle: prius)
        _ = ServiceRecord(date: fourMonthsAgo, odometer: 38_600, type: .tires, cost: 30, vehicle: prius)

        let model3 = Vehicle(name: "Model 3", make: "Tesla", model: "Model 3", fuelType: .electric, fuelUnit: .kwh, efficiencyUnit: .miPerKWh)
        context.insert(model3)
        model3.batteryCapacity = 75
        for (index, odometer) in [12_100.0, 12_340, 12_590].enumerated() {
            let date = calendar.date(byAdding: .day, value: -6 * (2 - index) - 2, to: .now) ?? .now
            _ = FillUp(date: date, odometer: odometer, volume: 62, pricePerUnit: 0.18, unit: .kwh, vehicle: model3, chargerType: .home)
        }
        try? context.save()
        return context
    }
}
#endif
