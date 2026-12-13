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

        let prius = Vehicle(name: "Prius Prime 2.0", make: "Toyota", model: "Prius Prime", fuelType: .plugInHybrid)
        context.insert(prius)
        for (index, odometer) in [41_200.0, 41_560, 41_930, 42_300].enumerated() {
            let date = calendar.date(byAdding: .day, value: -9 * (3 - index) - 1, to: .now) ?? .now
            _ = FillUp(date: date, odometer: odometer, volume: 7.1, pricePerUnit: 4.59, vehicle: prius)
        }

        let model3 = Vehicle(name: "Model 3", make: "Tesla", model: "Model 3", fuelType: .electric, fuelUnit: .kwh, efficiencyUnit: .miPerKWh)
        context.insert(model3)
        for (index, odometer) in [12_100.0, 12_340, 12_590].enumerated() {
            let date = calendar.date(byAdding: .day, value: -6 * (2 - index) - 2, to: .now) ?? .now
            _ = FillUp(date: date, odometer: odometer, volume: 62, pricePerUnit: 0.18, unit: .kwh, vehicle: model3, chargerType: .home)
        }
        try? context.save()
        return context
    }
}
#endif
