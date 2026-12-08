//
//  TestSupport.swift
//  Fuel LogTests
//
//  Shared helpers: an in-memory Core Data stack with the app's model, so every
//  test starts from an empty garage and touches no real store.
//

import Foundation
import CoreData
import FuelLogShared

enum TestStore {
    /// A fresh in-memory stack using the same model as the app.
    static func makeContext() throws -> NSManagedObjectContext {
        try FuelLogPersistence(mode: .inMemory).viewContext
    }

    static func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        var components = DateComponents()
        components.year = year; components.month = month; components.day = day; components.hour = hour
        components.timeZone = TimeZone(identifier: "America/Los_Angeles")
        return Calendar(identifier: .gregorian).date(from: components)!
    }
}

extension Vehicle {
    /// Adds a fill-up to this vehicle inside `context`.
    @discardableResult
    func addFillUp(in context: NSManagedObjectContext, date: Date, odometer: Double, volume: Double, price: Double = 4.0, full: Bool = true, grade: FuelGrade? = nil) -> FillUp {
        let fill = FillUp(date: date, odometer: odometer, volume: volume, pricePerUnit: price, isFullTank: full, unit: fuelUnit, grade: grade, vehicle: self)
        context.insert(fill)
        if fillUps == nil { fillUps = [] }
        fillUps?.append(fill)
        return fill
    }
}
