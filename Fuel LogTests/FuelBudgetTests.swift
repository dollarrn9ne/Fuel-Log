//
//  FuelBudgetTests.swift
//  Fuel LogTests
//
//  The monthly fuel budget: which logs count, and when the card turns amber or red.
//

import Testing
import Foundation
import CoreData
import FuelLogShared

struct FuelBudgetTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }

    @Test("No budget, or a zero budget, means no progress to show")
    func noBudget() throws {
        let context = try TestStore.makeContext()
        let vehicle = Vehicle(name: "Car")
        context.insert(vehicle)
        #expect(vehicle.budgetProgress() == nil)
        vehicle.monthlyBudget = 0
        #expect(vehicle.budgetProgress() == nil)
    }

    @Test("Only this month's fill-ups count; last month's and services never do")
    func spentThisMonth() throws {
        let context = try TestStore.makeContext()
        let vehicle = Vehicle(name: "Car")
        context.insert(vehicle)
        vehicle.monthlyBudget = 200
        vehicle.addFillUp(in: context, date: TestStore.date(2026, 12, 2), odometer: 1_000, volume: 10, price: 4)   // 40
        vehicle.addFillUp(in: context, date: TestStore.date(2026, 12, 14), odometer: 1_300, volume: 10, price: 5)  // 50
        vehicle.addFillUp(in: context, date: TestStore.date(2026, 11, 30), odometer: 900, volume: 10, price: 9)    // last month
        let service = ServiceRecord(date: TestStore.date(2026, 12, 10), odometer: 1_200, type: .tires, cost: 80, vehicle: vehicle)
        context.insert(service)
        vehicle.services = (vehicle.services ?? []) + [service]

        let progress = try #require(vehicle.budgetProgress(now: TestStore.date(2026, 12, 15), calendar: calendar))
        #expect(progress.budget == 200)
        #expect(progress.spent == 90)
        #expect(progress.remaining == 110)
        #expect(progress.level == .onTrack)
    }

    @Test("Levels: ahead of pace and nine tenths gone warn, past the budget is over")
    func levels() {
        #expect(BudgetProgress(budget: 100, spent: 40, monthElapsed: 0.5).level == .onTrack)
        #expect(BudgetProgress(budget: 100, spent: 61, monthElapsed: 0.5).level == .warning)
        #expect(BudgetProgress(budget: 100, spent: 95, monthElapsed: 0.99).level == .warning)
        #expect(BudgetProgress(budget: 100, spent: 100.01, monthElapsed: 0.2).level == .over)
        #expect(BudgetProgress(budget: 100, spent: 120, monthElapsed: 1).remaining == -20)
        #expect(BudgetProgress(budget: 100, spent: 120, monthElapsed: 1).isOver)
    }

    @Test("Month elapsed runs from 0 on the first to about half way mid-month")
    func monthElapsed() {
        let first = calendar.date(from: DateComponents(timeZone: calendar.timeZone, year: 2026, month: 12, day: 1))!
        #expect(BudgetProgress.monthElapsed(now: first, calendar: calendar) == 0)
        let sixteenth = calendar.date(from: DateComponents(timeZone: calendar.timeZone, year: 2026, month: 12, day: 16))!
        let elapsed = BudgetProgress.monthElapsed(now: sixteenth, calendar: calendar)
        #expect(abs(elapsed - 15.0 / 31.0) < 0.001)
    }
}
