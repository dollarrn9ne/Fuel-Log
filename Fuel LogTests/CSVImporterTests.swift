//
//  CSVImporterTests.swift
//  Fuel LogTests
//
//  Regression coverage for the importers that broke in the field: Fuelly's
//  current export (fixed in 2026.10.20) and the app's own native export.
//

import Testing
import Foundation
import CoreData
import FuelLogShared
@testable import Fuel_Log

@MainActor
struct CSVImporterTests {

    /// Fuelly's export as of 2026: a time column, "Filled Up" instead of a
    /// partial flag, Cost/Gallon ahead of Gallons, and service rows with no
    /// fuel mixed into the same file.
    static let fuellySample = """
    car_name,fuelup_date,time,odometer,gallons,cost/gallon,total cost,filled up,gas brand,notes
    Prius Prime,2026-04-19,10:57 AM,45210,7.512,4.199,31.54,Full,Costco,
    Prius Prime,2026-04-26,6:02 PM,45530,4.1,,16.81,Partial,Chevron,top up
    Prius Prime,2026-05-03,9:15 AM,45840,8.02,4.099,32.87,Reset,Costco,
    Prius Prime,2026-05-04,,45850,0,,,Full,,Oil change
    """

    @Test("Fuelly's current format imports every fuel row and skips service rows")
    func fuellyImport() async throws {
        let context = try TestStore.makeContext()
        let importer = CSVImporter()
        let added = await importer.performImport(data: Self.fuellySample, source: .fuelly, modelContext: context)

        let vehicles = try context.fetch(Vehicle.self)
        #expect(vehicles.count == 1)
        let car = try #require(vehicles.first)
        #expect(car.name == "Prius Prime")

        let fills = (car.fillUps ?? []).sorted { $0.date < $1.date }
        #expect(fills.count == 3, "the no-fuel service row must not become a fill-up")
        // 1 vehicle + 3 fill-ups + the "Since Day One" trip is excluded from the count.
        #expect(added == 4)

        #expect(fills[0].odometer == 45210)
        #expect(abs(fills[0].volume - 7.512) < 0.0001)
        #expect(abs(fills[0].pricePerUnit - 4.199) < 0.0001, "Cost/Gallon must not be mistaken for the volume column")
        #expect(fills[0].isFullTank)
        #expect(fills[0].location?.name == "Costco")

        #expect(fills[1].isFullTank == false, "Partial is the only non-full state")
        #expect(abs(fills[1].pricePerUnit - 16.81 / 4.1) < 0.0001, "price falls back to total / volume")
        #expect(fills[1].notes == "top up")

        #expect(fills[2].isFullTank, "Reset counts as a full tank")
        #expect(fills.map(\.missedPrevious) == [false, false, true], "Reset means the fill-up before it was missed")
        #expect(fills[2].location === fills[0].location, "the same brand reuses one station record")
    }

    @Test("Time column keeps same-day fill-ups apart")
    func fuellyTimesPreserved() async throws {
        let context = try TestStore.makeContext()
        let data = """
        car_name,fuelup_date,time,odometer,gallons,cost/gallon,filled up
        Car,2026-06-01,8:00 AM,100,5,4,Full
        Car,2026-06-01,6:30 PM,400,6,4,Full
        """
        _ = await CSVImporter().performImport(data: data, source: .fuelly, modelContext: context)
        let fills = try context.fetch(FillUp.self).sorted { $0.date < $1.date }
        #expect(fills.count == 2)
        let gap = fills[1].date.timeIntervalSince(fills[0].date)
        #expect(abs(gap - 10.5 * 3600) < 60)
    }

    @Test("Auto-detect routes a Fuelly header to the Fuelly importer")
    func autoDetectFuelly() async throws {
        let context = try TestStore.makeContext()
        let added = await CSVImporter().performImport(data: Self.fuellySample, source: .none, modelContext: context)
        #expect(added == 4)
    }

    @Test("A file that matches nothing imports nothing")
    func unrecognisedFile() async throws {
        let context = try TestStore.makeContext()
        let added = await CSVImporter().performImport(data: "foo,bar\n1,2\n", source: .fuelly, modelContext: context)
        #expect(added == 0)
        #expect(try context.count(of: Vehicle.self) == 0)
    }
}
