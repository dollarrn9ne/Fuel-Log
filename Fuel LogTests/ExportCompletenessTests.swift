//
//  ExportCompletenessTests.swift
//  Fuel LogTests
//
//  Fills in every attribute the data model has, sends the garage through the
//  backup and the CSV, and compares. A field added to the model later fails
//  here until the exports carry it.
//

import Testing
import Foundation
import CoreData
import PDFKit
import FuelLogShared
@testable import Fuel_Log

@MainActor
struct ExportCompletenessTests {
    /// Whole minutes, which is what the CSV keeps.
    private func day(_ month: Int, _ day: Int, year: Int = 2026) -> Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: 12, minute: 30))!
    }

    // MARK: A garage with everything filled in

    /// Raw values that must be real cases; every other text gets a unique one
    /// with the characters that break a CSV.
    private let rawValues: [String: [String: Any]] = [
        "Vehicle": [
            "name": "Tom's \"Daily\", blue", "fuelTypeRaw": "Gasoline", "odometerUnitRaw": "Kilometers", "fuelUnitRaw": FuelUnit.liters.rawValue,
            "efficiencyUnitRaw": EfficiencyUnit.allCases[1].rawValue, "currencyRaw": "EUR", "defaultGradeRaw": "Other",
            "secondFuelRaw": "CNG", "secondFuelUnitRaw": FuelUnit.cubicMeters.rawValue, "maintenanceSchedulesJSON": "[]",
        ],
        "FillUp": ["unitRaw": FuelUnit.cubicMeters.rawValue, "gradeRaw": "Other", "chargerTypeRaw": ChargerType.allCases[0].rawValue],
        "ServiceRecord": ["typeRaw": ServiceType.adBlue.rawValue],
        "TripCategory": ["mileageRateUnitRaw": "Kilometers"],
        "VehicleDocument": ["kindRaw": DocumentKind.allCases[1].rawValue],
        "VehicleExpense": ["categoryRaw": "Tolls", "repeatRaw": "Quarterly"],
        "VehicleTireSet": ["kindRaw": "Winter"],
        "GasLocation": ["latitude": 48.137154, "longitude": 11.576124],
    ]

    private func fill(_ object: NSManagedObject) {
        let entity = object.entity.name ?? ""
        for (index, key) in object.entity.attributesByName.keys.sorted().enumerated() {
            let attribute = object.entity.attributesByName[key]!
            if let value = rawValues[entity]?[key] { object.setValue(value, forKey: key); continue }
            switch attribute.attributeType {
            case .stringAttributeType: object.setValue("\(key), \"x\"\nline 2 é", forKey: key)
            case .doubleAttributeType: object.setValue(Double(index) + 11.25, forKey: key)
            case .integer64AttributeType: object.setValue(index + 3, forKey: key)
            case .booleanAttributeType: object.setValue(!(attribute.defaultValue as? Bool ?? false), forKey: key)
            case .dateAttributeType: object.setValue(day(1 + index % 12, 3 + index), forKey: key)
            case .binaryDataAttributeType: object.setValue(Data([UInt8(index), 7]), forKey: key)
            default: break // ids keep their own
            }
        }
    }

    private func fullGarage() throws -> NSManagedObjectContext {
        let context = try TestStore.makeContext()
        let car = Vehicle(name: "Car"), station = GasLocation(name: "S", latitude: 0, longitude: 0), work = TripCategory(name: "Work")
        for object in [car, station, work] { context.insert(object); fill(object) }
        let logs: [NSManagedObject] = [
            FillUp(volume: 1, pricePerUnit: 1, vehicle: car, location: station),
            ServiceRecord(date: .now, odometer: 1, type: .general, cost: 1, vehicle: car, location: station),
            Trip(name: "T", category: work, vehicle: car),
            VehicleDocument(kind: .insurance, expiryDate: .now, vehicle: car),
            VehicleExpense(amount: 1, category: .other, vehicle: car),
            VehicleTireSet(kind: .summer, vehicle: car),
        ]
        for object in logs { context.insert(object); fill(object) }
        (logs[5] as? VehicleTireSet)?.mounts = [.init(mountedOn: day(1, 5), mountedAt: 100, removedOn: day(3, 1), removedAt: 900), .init(mountedOn: day(11, 1), mountedAt: 2_000)]
        try context.save()
        return context
    }

    /// Every attribute that differs, apart from `omitted`.
    private func differences(_ entity: String, _ source: NSManagedObjectContext, _ target: NSManagedObjectContext, omitting omitted: Set<String> = []) throws -> [String] {
        let request = NSFetchRequest<NSManagedObject>(entityName: entity)
        let before = try source.fetch(request), after = try target.fetch(request).filter { ($0 as? Trip)?.isWholeLog != true }
        guard before.count == 1, after.count == 1 else { return ["\(entity): \(before.count) became \(after.count)"] }
        return before[0].entity.attributesByName.keys.sorted().filter { !omitted.contains($0) }.compactMap { key in
            let old = before[0].value(forKey: key) as? NSObject, new = after[0].value(forKey: key) as? NSObject
            if let old = old as? Double, let new = new as? Double, abs(old - new) < 1e-9 { return nil }
            return old == new ? nil : "\(entity).\(key): \(String(describing: old)) became \(String(describing: new))"
        }
    }

    // MARK: Backup

    @Test("The backup brings back every field of every record")
    func backup() throws {
        let source = try fullGarage(), target = try TestStore.makeContext()
        try FullBackup.restore(from: FullBackup.exportData(context: source), context: target)
        // Share links are kept apart: they must survive a restore, not come from it.
        for entity in FuelLogManagedObjectModel.shared.entities.compactMap(\.name) where entity != "ShareToken" {
            #expect(try differences(entity, source, target) == [])
        }
        let car = try #require(try target.fetch(Vehicle.self).first)
        #expect(car.fillUps?.first?.location?.name == car.services?.first?.location?.name && car.fillUps?.first?.location != nil)
        #expect(car.trips?.first?.category != nil)
        #expect(car.tireSets?.first?.mounts.count == 2)
    }

    @Test("A trip that belongs to no vehicle survives a restore")
    func looseTrip() throws {
        let source = try TestStore.makeContext(), target = try TestStore.makeContext()
        let work = TripCategory(name: "Work")
        source.insert(work)
        source.insert(Trip(name: "Rental", startDate: day(2, 1), endDate: day(2, 2), startOdometer: 10, endOdometer: 60, category: work))
        try source.save()
        try FullBackup.restore(from: FullBackup.exportData(context: source), context: target)
        let trip = try #require(try target.fetch(Trip.self).first)
        #expect(trip.name == "Rental" && trip.distance == 50 && trip.category?.name == "Work" && trip.vehicle == nil)
    }

    // MARK: CSV

    /// Files don't fit in a line of text, and log ids are made anew.
    private let csvOmits: [String: Set<String>] = [
        "Vehicle": ["id", "photoData"],
        "FillUp": ["id", "receiptData", "pdfData"],
        "ServiceRecord": ["id", "receiptData", "pdfData"],
        "VehicleExpense": ["id", "receiptData", "pdfData"],
        "VehicleDocument": ["photoData", "pdfData"],
        "GasLocation": ["id"],
        "TripCategory": ["id"],
        "Trip": [],
        "VehicleTireSet": [],
    ]

    @Test("The CSV brings back every field except files, and only once")
    func csv() async throws {
        let source = try fullGarage(), target = try TestStore.makeContext()
        let text = NativeCSVWriter.csv(for: try source.fetch(Vehicle.self))
        let added = await CSVImporter().performImport(data: text, source: .none, modelContext: target)
        #expect(added == 7, "the vehicle and its six records")
        for (entity, omitted) in csvOmits {
            #expect(try differences(entity, source, target, omitting: omitted) == [])
        }
        let again = await CSVImporter().performImport(data: text, source: .none, modelContext: target)
        #expect(again == 0)
        #expect(try target.count(of: VehicleTireSet.self) == 1 && target.count(of: VehicleDocument.self) == 1)
    }

    @Test("Two alike in one file both arrive; importing it again adds neither")
    func alike() async throws {
        let source = try TestStore.makeContext(), target = try TestStore.makeContext()
        let car = Vehicle(name: "Car")
        source.insert(car)
        for _ in 0..<2 { source.insert(VehicleExpense(date: day(3, 1), amount: 5, category: .tolls, vehicle: car)) }
        source.insert(ServiceRecord(date: day(3, 1), odometer: 10, type: .general, cost: 40, vehicle: car))
        source.insert(ServiceRecord(date: day(3, 1), odometer: 10, type: .general, cost: 90, vehicle: car))
        try source.save()
        let text = NativeCSVWriter.csv(for: [car])
        for _ in 0..<2 { _ = await CSVImporter().performImport(data: text, source: .none, modelContext: target) }
        #expect(try target.count(of: VehicleExpense.self) == 2)
        #expect(try target.fetch(ServiceRecord.self).map(\.cost).sorted() == [40, 90])
    }

    @Test("Every line has the header's columns")
    func columns() throws {
        let car = try #require(try fullGarage().fetch(Vehicle.self).first)
        car.notesFree()
        let lines = NativeCSVWriter.csv(for: [car]).split(separator: "\n")
        let columns = lines[0].split(separator: ",", omittingEmptySubsequences: false).count
        #expect(columns == CSVImporter.gradeNameColumn + 1)
        for line in lines.dropFirst() where !line.contains("{") {
            #expect(line.components(separatedBy: "\",\"").count == columns)
        }
    }

    // Repeated: the order stations load in is random, and it mattered once.
    @Test("A station without a position doesn't borrow another one's", arguments: 0..<10)
    func unplacedStation(_ run: Int) async throws {
        let source = try TestStore.makeContext(), target = try TestStore.makeContext()
        let car = Vehicle(name: "Car")
        source.insert(car)
        for (index, place) in [(0.0, 0.0), (48.1, 11.5), (0.0, 0.0), (50.1, 8.6)].enumerated() {
            let station = GasLocation(name: "Shell", latitude: place.0, longitude: place.1)
            source.insert(station)
            car.addFillUp(in: source, date: day(3, index + 1), odometer: Double(index), volume: 10).location = station
        }
        try source.save()
        let text = NativeCSVWriter.csv(for: [car])
        for _ in 0..<2 { _ = await CSVImporter().performImport(data: text, source: .none, modelContext: target) }
        let fills = try target.fetch(FillUp.self).sorted(by: FillUp.isEarlier)
        #expect(fills.map { $0.location?.latitude } == [0, 48.1, 0, 50.1])
        #expect(try target.count(of: GasLocation.self) == 3)
    }

    @Test("Fill-ups logged at the same time always count in odometer order")
    func sameMinute() throws {
        for _ in 0..<10 {
            let context = try TestStore.makeContext()
            let car = Vehicle(name: "Car")
            context.insert(car)
            for step in [3.0, 1, 4, 0, 2, 5].shuffled() { car.addFillUp(in: context, date: day(3, 1), odometer: 1_000 + step * 300, volume: 10 + step) }
            #expect(abs((car.averageEfficiency ?? 0) - 1_500 / 65) < 0.001)
            #expect(car.segmentEfficiencies().count == 5)
        }
    }

    // MARK: Reports

    private func reportGarage() throws -> (NSManagedObjectContext, [Vehicle], Trip) {
        let context = try TestStore.makeContext()
        let us = Vehicle(name: "Truck \"A\""), eu = Vehicle(name: "Polo", odometerUnit: .kilometers, currency: .eur)
        context.insert(us); context.insert(eu)
        context.insert(Trip(name: "Since Day One - Truck", startDate: .distantPast, endDate: .distantFuture, vehicle: us))
        let work = TripCategory(name: "Work, \"client\"")
        context.insert(work)
        work.mileageRate = 0.5
        us.addFillUp(in: context, date: day(1, 10), odometer: 1_000, volume: 10, price: 4)
        let charge = us.addFillUp(in: context, date: day(1, 20), odometer: 1_200, volume: 20, price: 0.5)
        charge.unitRaw = FuelUnit.kwh.rawValue; charge.sessionFee = 2
        context.insert(ServiceRecord(date: day(2, 1), odometer: 0, type: .oilChange, cost: 60, vehicle: us))
        context.insert(VehicleExpense(date: day(1, 5), amount: 100, category: .insurance, name: "Policy", odometer: 990, repeats: .monthly, repeatEndDate: day(3, 5), vehicle: us))
        context.insert(Trip(name: "Visit", startDate: day(2, 2), endDate: day(2, 2), startOdometer: 1_200, endOdometer: 1_300.1, category: work, vehicle: us))
        eu.addFillUp(in: context, date: day(2, 3), odometer: 5_000, volume: 40, price: 1.5)
        context.insert(Trip(name: "Alps", startDate: day(2, 4), endDate: day(2, 5), startOdometer: 5_000, endOdometer: 5_300, vehicle: eu))
        let rental = Trip(name: "Rental", startDate: day(2, 6), endDate: day(2, 6), startOdometer: 0, endOdometer: 40, category: work)
        context.insert(rental)
        try context.save()
        return (context, [us, eu], rental)
    }

    @Test("The tax report's figures match the app's own, each in its own currency and unit")
    func taxRecords() throws {
        let (_, cars, rental) = try reportGarage()
        let records = ReportWriter.taxRecords(for: cars, looseTrips: [rental]) { _ in true }
        #expect(!records.contains { $0.description.hasPrefix("Since Day One") })
        #expect(records.count == 10, "3 fill-ups, a service, 3 payments, 3 trips")
        for car in cars {
            let total = records.filter { $0.vehicleName == car.name }.reduce(0) { $0 + $1.cost }
            #expect(abs(total - (car.totalCost + car.expenseCost())) < 0.001)
            #expect(records.filter { $0.vehicleName == car.name }.allSatisfy { $0.currencyCode == car.currencyRaw && $0.distanceUnit == car.odometerUnit })
        }
        #expect(records.filter { $0.category == "Insurance" }.map(\.endOdometer) == ["990", "", ""])
        #expect(records.first { $0.category == "Maintenance" }?.endOdometer == "")
        #expect(abs((records.first { $0.description == "Visit" }?.mileageValue ?? 0) - 50.05) < 0.001)
        #expect(records.first { $0.description == "Rental" }?.mileageValue == 20)

        let csv = ReportWriter.taxCSV(records)
        #expect(csv.contains("\"2026-01-20\",\"Expense\",\"Truck \"\"A\"\"\",\"Fuel\",\"Fuel Station\",\"\",\"1200\",\"\",\"12.00\",\"\",\"\",\"USD\",\"Miles\""))
        #expect(csv.contains("\"Work, \"\"client\"\"\",\"Visit\",\"1200\",\"1300.1\",\"100.1\",\"\",\"Visit\",\"50.05\",\"USD\",\"Miles\""))
    }

    @Test("The PDFs show both currencies and both units")
    func pdfs() throws {
        let (_, cars, rental) = try reportGarage()
        let records = ReportWriter.taxRecords(for: cars, looseTrips: [rental]) { _ in true }
        let tax = ReportWriter.taxPDF(records, vehicleLabel: "All", timeframeLabel: "2026", currencyCode: "USD", distanceUnit: .miles)
        let text = try #require(PDFDocument(data: tax)?.string)
        // Truck: 40 + 12 + 60 + 300. Trips: 100.1 + 40 miles, 300 km.
        #expect(text.contains("€60.00 + $412.00"), "\(text)")
        #expect(text.contains("140 Miles + 300 Kilometers"))
        #expect(text.contains("$70.05"))
        let services = ReportWriter.serviceRecords(for: cars) { _ in true }
        let service = ReportWriter.servicePDF(services, vehicleLabel: "All", timeframeLabel: "2026", currencyCode: "USD")
        #expect(PDFDocument(data: service)?.string?.contains("$60.00") == true)
        #expect(ReportWriter.serviceCSV(services).contains("\"2026-02-01\",\"Oil Change\",\"Truck \"\"A\"\"\",\"\",\"\",\"60.00\",\"\",\"USD\",\"Miles\""))
        try tax.write(to: URL(fileURLWithPath: "/tmp/tax-report.pdf"))
        try service.write(to: URL(fileURLWithPath: "/tmp/service-report.pdf"))
    }
}

private extension Vehicle {
    /// One line per record, so lines can be counted.
    func notesFree() {
        name = "Car"
        for fill in fillUps ?? [] { fill.notes = ""; fill.customGradeLabel = ""; fill.ratePlanName = ""; fill.location = nil }
        for service in services ?? [] { service.notes = ""; service.location = nil }
        for expense in expenses ?? [] { expense.notes = ""; expense.name = "" }
        for document in documents ?? [] { document.notes = ""; document.name = "" }
        for tires in tireSets ?? [] { tires.notes = ""; tires.name = "" }
        for trip in trips ?? [] { trip.name = ""; trip.category = nil }
    }
}
