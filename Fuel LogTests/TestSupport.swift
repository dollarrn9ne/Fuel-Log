//
//  TestSupport.swift
//  Fuel LogTests
//
//  Shared helpers: an in-memory SwiftData container with the app's schema,
//  so every test starts from an empty garage and touches no real store.
//

import Foundation
import SwiftData
import FuelLogShared

enum TestStore {
    /// A fresh in-memory container using the same schema as the app.
    static func makeContext() throws -> ModelContext {
        let config = ModelConfiguration(schema: FuelLogContainer.sharedSchema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: FuelLogContainer.sharedSchema, configurations: [config])
        return ModelContext(container)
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
    func addFillUp(in context: ModelContext, date: Date, odometer: Double, volume: Double, price: Double = 4.0, full: Bool = true, grade: FuelGrade? = nil) -> FillUp {
        let fill = FillUp(date: date, odometer: odometer, volume: volume, pricePerUnit: price, isFullTank: full, unit: fuelUnit, grade: grade, vehicle: self)
        context.insert(fill)
        if fillUps == nil { fillUps = [] }
        fillUps?.append(fill)
        return fill
    }
}
