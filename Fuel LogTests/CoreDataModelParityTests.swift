//
//  CoreDataModelParityTests.swift
//  Fuel LogTests
//
//  Proves the hand-written Core Data model (FuelLogManagedObjectModel) is the
//  same model SwiftData derives from the @Model classes, so the family-sharing
//  stack can open the existing store and CloudKit records without migration.
//

import Testing
import Foundation
import CoreData
import FuelLogShared

struct CoreDataModelParityTests {
    private func hex(_ data: Data) -> String { data.map { String(format: "%02x", $0) }.joined() }

    /// Per-entity version hashes of the model SwiftData derived from the
    /// original `@Model` classes (plus later additive fields, noted inline), captured 2026-12-07 with
    /// `NSManagedObjectModel.makeManagedObjectModel(for:)` on iOS 27.2 and
    /// equal to `NSStoreModelVersionHashes` in every store the app has written.
    /// If a hash here changes, the store needs a migration and the CloudKit
    /// schema a review; change this table only on purpose.
    static let swiftDataVersionHashes: [String: String] = [
        // 2026-12-15: monthlyBudget, then monthlyChargingBudget added (optional doubles); stores migrate lightly.
        // 2026-12-16: the `documents` to-many relationship (vehicle documents) changed the hash again.
        // 2026-12-28: licensePlate and the `expenses` relationship; missedPrevious on FillUp; mileage rate on TripCategory.
        "Vehicle": "4d99a9cd6d768169177fe6d88271215b44e62d4337bf0815480a7bc06d73177f",
        "FillUp": "65cac06ba1977084ea4e843694d85a6b4706b2f7d3a1a211321a18c57d8a00b3",
        "ServiceRecord": "4551c2a2a2508b45e9bbe5639cd47e356d1c4f8c54ba042989bfa72026c5e660",
        "GasLocation": "c3630a915a0324376bfabdb3b892a94c85f1f08c444f0724f86b523ee4df28e5",
        "Trip": "0e25d9df0a476118a2638ac4bb258eb2f04ab2564e3fbd4098b962d6ea2c5364",
        "TripCategory": "3163dbabb9d16ee7f440ef9327784f2ba2416319f3d8777842f4f45c954a938b",
        "ShareToken": "d7738c424468ab1214bd6f556ca0248dee6d38fa729ca27e38b3eb40192499d5",
        // 2026-12-16: new entity for document expiry reminders (additive; CloudKit gets CD_VehicleDocument).
        "VehicleDocument": "a7c4b376278703b15ac3cc95b14c05cd58ec2417403ce0621e488a848aefb66c",
        // 2026-12-28: new entity for parking, tolls, insurance and the like (additive; CloudKit gets CD_VehicleExpense).
        "VehicleExpense": "d964536b4eb79cc0ed31c627f125246c48a3a1966c68b47b5e4ade56c8c11ee6",
    ]

    @Test("Every entity version hash matches the SwiftData-derived model")
    func versionHashesMatchSwiftData() {
        let ours = FuelLogManagedObjectModel.shared
        #expect(Set(ours.entitiesByName.keys) == Set(Self.swiftDataVersionHashes.keys))
        for (name, expected) in Self.swiftDataVersionHashes {
            #expect(ours.entityVersionHashesByName[name].map(hex) == expected, "Entity \(name) differs from the model the store was written with")
        }
    }

    @Test("The private store URL is the file SwiftData has been writing")
    func storeURLMatchesSwiftData() {
        // SwiftData, given one app group in the entitlements, used
        // <group>/Library/Application Support/default.store.
        let group = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: FuelLogPersistence.appGroupIdentifier)
        let expected = group?.appendingPathComponent("Library/Application Support/default.store")
        #expect(expected?.standardizedFileURL == FuelLogPersistence.privateStoreURL.standardizedFileURL)
    }

    /// Opened with automatic *lightweight* migration only: an additive change
    /// (a new optional attribute) must still load; anything needing a custom
    /// mapping model fails inference here and fails this test.
    @Test("The on-disk store opens with at most a lightweight migration")
    func liveStoreOpensWithoutMigration() throws {
        let storeURL = FuelLogPersistence.privateStoreURL
        guard FileManager.default.fileExists(atPath: storeURL.path) else {
            // Fresh simulator without an app store yet: nothing to compare.
            return
        }
        // Open a copy, never the live file (the app host has it open through SwiftData).
        let copyDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("FuelLogParity-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: copyDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: copyDirectory) }
        for suffix in ["", "-wal", "-shm"] {
            let source = URL(fileURLWithPath: storeURL.path + suffix)
            if FileManager.default.fileExists(atPath: source.path) {
                try FileManager.default.copyItem(at: source, to: copyDirectory.appendingPathComponent("default.store" + suffix))
            }
        }
        let copyURL = copyDirectory.appendingPathComponent("default.store")

        let container = NSPersistentContainer(name: "FuelLogParity", managedObjectModel: FuelLogManagedObjectModel.shared)
        let description = NSPersistentStoreDescription(url: copyURL)
        description.shouldMigrateStoreAutomatically = true
        description.shouldInferMappingModelAutomatically = true
        description.setOption(true as NSNumber, forKey: NSPersistentHistoryTrackingKey)
        container.persistentStoreDescriptions = [description]
        var loadError: Error?
        container.loadPersistentStores { _, error in loadError = error }
        #expect(loadError == nil, "Store failed to load with lightweight migration: \(String(describing: loadError))")
        guard loadError == nil else { return }

        let context = container.viewContext
        var counts: [String: Int] = [:]
        for name in FuelLogManagedObjectModel.shared.entitiesByName.keys.sorted() {
            counts[name] = try context.count(for: NSFetchRequest<NSManagedObject>(entityName: name))
        }
        var report = counts.sorted(by: { $0.key < $1.key }).map { "\($0.key): \($0.value)" }

        // Read a vehicle back through Core Data to be sure attributes decode.
        let vehicles = try context.fetch(NSFetchRequest<NSManagedObject>(entityName: FuelLogManagedObjectModel.vehicleEntityName))
        for vehicle in vehicles {
            #expect(vehicle.value(forKey: "id") is UUID)
            #expect(vehicle.value(forKey: "name") is String)
            let fillUps = vehicle.value(forKey: "fillUps") as? Set<NSManagedObject> ?? []
            let services = vehicle.value(forKey: "services") as? Set<NSManagedObject> ?? []
            let trips = vehicle.value(forKey: "trips") as? Set<NSManagedObject> ?? []
            report.append("Vehicle \(vehicle.value(forKey: "name") ?? "?"): \(fillUps.count) fill-ups, \(services.count) services, \(trips.count) trips")
        }
        // Swift Testing does not forward print() to xcodebuild; the result bundle keeps attachments.
        Attachment.record(report.joined(separator: "\n"), named: "store-counts.txt")
    }

    @Test("A deleted, saved object still reads its non-optional attributes without trapping")
    @MainActor func deletedObjectReadsSafely() throws {
        // SwiftUI compares the previous rows while a list animates a deletion,
        // so `id`, `date` and `name` on a gone object must return defaults.
        let context = try FuelLogPersistence(mode: .inMemory).viewContext
        let vehicle = Vehicle(name: "Gone Car")
        context.insert(vehicle)
        let fill = FillUp(date: Date(), odometer: 10, volume: 1, pricePerUnit: 1, notes: "bye", vehicle: vehicle)
        try context.save()
        let originalID = fill.id

        context.delete(fill)
        try context.save()

        #expect(fill.isDeleted || fill.managedObjectContext == nil)
        let afterID = fill.id
        #expect(afterID == afterID, "reading id must not trap")
        #expect(afterID != originalID || fill.managedObjectContext != nil)
        _ = fill.date
        _ = fill.notes
        _ = fill.unitRaw
        _ = fill.volume
        _ = vehicle.fillUps
        #expect(vehicle.fillUps?.isEmpty == true)
    }

    @Test("Convenience initializers create objects the way the app does")
    func convenienceInitsRoundTrip() throws {
        let context = try FuelLogPersistence(mode: .inMemory).viewContext

        // App pattern 1: create, insert, then relate children to the inserted parent.
        let vehicle = Vehicle(name: "Parity Car", make: "Toyota", model: "Prius", year: 2024, fuelType: .plugInHybrid)
        #expect(vehicle.managedObjectContext == nil)
        context.insert(vehicle)
        let fill = FillUp(date: Date(), odometer: 1000, volume: 8, pricePerUnit: 4, vehicle: vehicle)
        #expect(fill.managedObjectContext === context, "a child of an inserted parent joins its context, as SwiftData did")
        context.insert(fill)
        try context.save()

        #expect(vehicle.year == 2024)
        #expect(vehicle.fillUps?.count == 1)
        #expect(fill.vehicle === vehicle)
        #expect(fill.odometer == 1000)
        #expect(fill.durationMinutes == nil)
        fill.durationMinutes = 45
        #expect(fill.durationMinutes == 45)
        vehicle.tankCapacity = nil
        #expect(vehicle.tankCapacity == nil)

        // App pattern 2: relate two not-yet-inserted objects, then insert both.
        let station = GasLocation(name: "Costco", latitude: 1, longitude: 2)
        let second = FillUp(volume: 9, pricePerUnit: 3.5, vehicle: vehicle, location: station)
        context.insert(station)
        context.insert(second)
        vehicle.fillUps?.append(second)
        try context.save()
        #expect(vehicle.fillUps?.count == 2)
        #expect(station.fillUps?.count == 1)

        let fetched = try context.fetch(Vehicle.self, sortBy: [NSSortDescriptor(key: "name", ascending: true)])
        #expect(fetched.count == 1)
        #expect(try context.count(of: FillUp.self) == 2)
        #expect(try context.count(of: FillUp.self, predicate: NSPredicate(format: "volume > %f", 8.5)) == 1)

        // Cascade: deleting the vehicle removes its fill-ups, keeps the station.
        context.delete(vehicle)
        try context.save()
        #expect(try context.count(of: FillUp.self) == 0)
        #expect(try context.count(of: GasLocation.self) == 1)
    }
}
