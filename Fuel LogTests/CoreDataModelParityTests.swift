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
import SwiftData
import FuelLogShared

struct CoreDataModelParityTests {
    private func hex(_ data: Data) -> String { data.map { String(format: "%02x", $0) }.joined() }

    @Test("Every entity version hash matches the SwiftData-derived model")
    func versionHashesMatchSwiftData() throws {
        guard #available(iOS 26.0, *) else { return }
        let derived = try #require(NSManagedObjectModel.makeManagedObjectModel(for: FuelLogContainer.sharedSchema))
        let ours = FuelLogManagedObjectModel.shared

        #expect(Set(ours.entitiesByName.keys) == Set(derived.entitiesByName.keys))
        for (name, derivedHash) in derived.entityVersionHashesByName {
            let ourHash = ours.entityVersionHashesByName[name]
            #expect(ourHash.map(hex) == hex(derivedHash), "Entity \(name) differs; compare properties with the derived model")
            if ourHash.map(hex) != hex(derivedHash), let a = ours.entitiesByName[name], let b = derived.entitiesByName[name] {
                for (property, description) in b.propertiesByName where a.propertiesByName[property].map({ hex($0.versionHash) }) != hex(description.versionHash) {
                    Issue.record("  \(name).\(property) mismatch (ours: \(a.propertiesByName[property].map { hex($0.versionHash) } ?? "missing"))")
                }
            }
        }
    }

    @Test("The private store URL is the file SwiftData has been writing")
    func storeURLMatchesSwiftData() {
        let swiftDataURL = ModelConfiguration(schema: FuelLogContainer.sharedSchema, isStoredInMemoryOnly: false).url
        #expect(FuelLogPersistence.privateStoreURL.standardizedFileURL == swiftDataURL.standardizedFileURL)
    }

    @Test("The on-disk store is compatible with the model and opens without migration")
    func liveStoreOpensWithoutMigration() throws {
        let storeURL = FuelLogPersistence.privateStoreURL
        guard FileManager.default.fileExists(atPath: storeURL.path) else {
            // Fresh simulator without an app store yet: nothing to compare.
            return
        }
        let metadata = try NSPersistentStoreCoordinator.metadataForPersistentStore(type: .sqlite, at: storeURL)
        #expect(FuelLogManagedObjectModel.shared.isConfiguration(withName: nil, compatibleWithStoreMetadata: metadata))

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
        description.shouldMigrateStoreAutomatically = false
        description.shouldInferMappingModelAutomatically = false
        description.setOption(true as NSNumber, forKey: NSPersistentHistoryTrackingKey)
        container.persistentStoreDescriptions = [description]
        var loadError: Error?
        container.loadPersistentStores { _, error in loadError = error }
        #expect(loadError == nil, "Store failed to load without migration: \(String(describing: loadError))")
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

    @Test("An in-memory stack loads and round-trips an insert")
    func inMemoryStackRoundTrips() throws {
        let persistence = try FuelLogPersistence(mode: .inMemory)
        let context = persistence.viewContext
        let vehicle = NSEntityDescription.insertNewObject(forEntityName: FuelLogManagedObjectModel.vehicleEntityName, into: context)
        vehicle.setValue(UUID(), forKey: "id")
        vehicle.setValue("Parity Car", forKey: "name")
        let fillUp = NSEntityDescription.insertNewObject(forEntityName: FuelLogManagedObjectModel.fillUpEntityName, into: context)
        fillUp.setValue(UUID(), forKey: "id")
        fillUp.setValue(Date(), forKey: "date")
        fillUp.setValue(vehicle, forKey: "vehicle")
        try context.save()

        let fetched = try context.fetch(NSFetchRequest<NSManagedObject>(entityName: FuelLogManagedObjectModel.vehicleEntityName))
        #expect(fetched.count == 1)
        #expect((fetched.first?.value(forKey: "fillUps") as? Set<NSManagedObject>)?.count == 1)
        #expect((fillUp.value(forKey: "vehicle") as? NSManagedObject) === vehicle)
    }
}
