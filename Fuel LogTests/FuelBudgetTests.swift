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

@MainActor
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
        #expect(vehicle.budgetProgress(for: .fuel) == nil)
        #expect(vehicle.budgetProgresses().isEmpty)
        #expect(!vehicle.hasBudget)
        vehicle.monthlyBudget = 0
        #expect(vehicle.budgetProgress(for: .fuel) == nil)
        #expect(!vehicle.hasBudget)
    }

    @Test("A plug-in keeps fuel and charging apart; an EV has no fuel budget at all")
    func splitBudgets() throws {
        let context = try TestStore.makeContext()
        let vehicle = Vehicle(name: "Prius", fuelType: .plugInHybrid)
        context.insert(vehicle)
        vehicle.monthlyBudget = 100
        vehicle.monthlyChargingBudget = 40
        vehicle.addFillUp(in: context, date: TestStore.date(2026, 12, 3), odometer: 1_000, volume: 10, price: 3)   // fuel 30
        let charge = FillUp(date: TestStore.date(2026, 12, 9), odometer: 1_200, volume: 20, pricePerUnit: 0.5, unit: .kwh, vehicle: vehicle) // charging 10
        context.insert(charge)
        vehicle.fillUps?.append(charge)

        let now = TestStore.date(2026, 12, 15)
        let progresses = vehicle.budgetProgresses(now: now, calendar: calendar)
        #expect(progresses.map(\.kind) == [.fuel, .charging])
        #expect(progresses[0].spent == 30)
        #expect(progresses[0].remaining == 70)
        #expect(progresses[1].spent == 10)
        #expect(progresses[1].remaining == 30)
        #expect(vehicle.hasBudget)

        // A fuel budget left over from before a car became electric is ignored.
        let ev = Vehicle(name: "Leaf", fuelType: .electric)
        context.insert(ev)
        ev.monthlyBudget = 100
        #expect(ev.budgetKinds == [.charging])
        #expect(ev.budgetProgresses(now: now, calendar: calendar).isEmpty)
        #expect(!ev.hasBudget)
        ev.monthlyChargingBudget = 50
        #expect(ev.budgetProgresses(now: now, calendar: calendar).map(\.kind) == [.charging])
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

        let progress = try #require(vehicle.budgetProgress(for: .fuel, now: TestStore.date(2026, 12, 15), calendar: calendar))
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
