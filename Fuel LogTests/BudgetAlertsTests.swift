//
//  BudgetAlertsTests.swift
//  Fuel LogTests
//
//  Which budget crossings produce an alert, and the wording of each.
//

import Testing
import Foundation
import FuelLogShared
@testable import Fuel_Log

struct BudgetAlertsTests {
    @Test("Stages: nothing below nine tenths, one at nine tenths, two once over")
    func stages() {
        #expect(BudgetAlerts.stage(of: BudgetProgress(kind: .fuel, budget: 100, spent: 89, monthElapsed: 0.5)) == 0)
        #expect(BudgetAlerts.stage(of: BudgetProgress(kind: .fuel, budget: 100, spent: 90, monthElapsed: 0.5)) == 1)
        #expect(BudgetAlerts.stage(of: BudgetProgress(kind: .fuel, budget: 100, spent: 100, monthElapsed: 0.5)) == 1)
        #expect(BudgetAlerts.stage(of: BudgetProgress(kind: .charging, budget: 100, spent: 100.5, monthElapsed: 0.5)) == 2)
    }

    @Test("The storage key is per vehicle, kind and calendar month")
    func storageKey() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let id = UUID()
        let december = calendar.date(from: DateComponents(year: 2026, month: 12, day: 15))!
        let january = calendar.date(from: DateComponents(year: 2027, month: 1, day: 2))!
        let fuel = BudgetAlerts.storageKey(vehicleID: id, kind: .fuel, now: december, calendar: calendar)
        let charging = BudgetAlerts.storageKey(vehicleID: id, kind: .charging, now: december, calendar: calendar)
        let nextMonth = BudgetAlerts.storageKey(vehicleID: id, kind: .fuel, now: january, calendar: calendar)
        #expect(fuel.hasSuffix(".fuel.2026-12"))
        #expect(fuel != charging)
        #expect(fuel != nextMonth)
    }

    @Test("Wording names the kind and whether it is close or over")
    func wording() {
        let close = BudgetAlerts.body(for: BudgetProgress(kind: .fuel, budget: 100, spent: 92, monthElapsed: 0.5), currencyCode: "USD")
        #expect(close.contains("fuel budget"))
        #expect(close.contains("left"))
        let over = BudgetAlerts.body(for: BudgetProgress(kind: .charging, budget: 50, spent: 60, monthElapsed: 0.5), currencyCode: "USD")
        #expect(over.contains("charging budget"))
        #expect(over.contains("over"))
    }
}
