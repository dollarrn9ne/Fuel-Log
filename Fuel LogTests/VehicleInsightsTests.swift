//
//  VehicleInsightsTests.swift
//  Fuel LogTests
//
//  The period windows and spend summary behind the Siri intents and the
//  on-device assistant.
//

import Testing
import Foundation
import CoreData
import FuelLogShared
@testable import Fuel_Log

@MainActor
struct VehicleInsightsTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }

    @Test("Last month covers the whole previous calendar month")
    func lastMonthInterval() throws {
        let now = TestStore.date(2026, 12, 6)
        let interval = try #require(ReportPeriod.lastMonth.dateInterval(now: now, calendar: calendar))
        #expect(interval.start == TestStore.date(2026, 11, 1, hour: 0))
        #expect(interval.end == TestStore.date(2026, 12, 1, hour: 0))
        // The end instant belongs to the next month.
        #expect(interval.containsExclusive(TestStore.date(2026, 11, 30, hour: 23)))
        #expect(!interval.containsExclusive(interval.end))
    }

    @Test("Last year is the previous calendar year; all time has no bounds")
    func yearIntervals() throws {
        let now = TestStore.date(2026, 12, 6)
        let lastYear = try #require(ReportPeriod.lastYear.dateInterval(now: now, calendar: calendar))
        #expect(lastYear.start == TestStore.date(2025, 1, 1, hour: 0))
        #expect(lastYear.end == TestStore.date(2026, 1, 1, hour: 0))
        #expect(ReportPeriod.allTime.dateInterval(now: now, calendar: calendar) == nil)
    }

    @Test("Spend summary counts only entries inside the period and splits fuel from charging")
    func spendSummary() throws {
        let context = try TestStore.makeContext()
        let vehicle = Vehicle(name: "Prius", fuelType: .plugInHybrid)
        context.insert(vehicle)
        vehicle.addFillUp(in: context, date: TestStore.date(2026, 11, 3), odometer: 1000, volume: 10, price: 4)   // $40
        vehicle.addFillUp(in: context, date: TestStore.date(2026, 11, 20), odometer: 1300, volume: 5, price: 4)   // $20
        vehicle.addFillUp(in: context, date: TestStore.date(2026, 12, 2), odometer: 1500, volume: 8, price: 4)    // outside the window
        let charge = FillUp(date: TestStore.date(2026, 11, 10), volume: 20, pricePerUnit: 0.5, unit: .kwh, vehicle: vehicle, sessionFee: 2) // $12 incl. fee
        context.insert(charge)
        vehicle.fillUps?.append(charge)

        let interval = ReportPeriod.lastMonth.dateInterval(now: TestStore.date(2026, 12, 6), calendar: calendar)
        let summary = FuelSpendSummary(vehicle: vehicle, interval: interval)
        #expect(summary.fillUpCount == 2)
        #expect(summary.fuelVolume == 15)
        #expect(summary.fuelCost == 60)
        #expect(summary.chargeCount == 1)
        #expect(summary.energyKWh == 20)
        #expect(summary.chargeCost == 12)
        #expect(summary.totalCost == 72)

        let everything = FuelSpendSummary(vehicle: vehicle, interval: nil)
        #expect(everything.fillUpCount == 3)
        #expect(everything.totalCost == 104)
    }

    @Test("Maintenance sentence reports the soonest schedule")
    func maintenanceSentence() throws {
        let context = try TestStore.makeContext()
        let vehicle = Vehicle(name: "Prius")
        vehicle.maintenanceInterval = 5000
        vehicle.maintenanceIntervalMonths = 0
        context.insert(vehicle)
        vehicle.addFillUp(in: context, date: TestStore.date(2026, 1, 1), odometer: 10_000, volume: 10)
        vehicle.addFillUp(in: context, date: TestStore.date(2026, 6, 1), odometer: 13_000, volume: 10)
        let sentence = VehicleFacts.maintenanceSentence(for: vehicle, now: TestStore.date(2026, 6, 2))
        #expect(sentence.contains("2,000"))
    }
    /// A device set to the Islamic calendar still means the Western month and
    /// year when a question names one.
    @Test func namedMonthsAreWesternOnOtherCalendars() {
        var islamic = Calendar(identifier: .islamicUmmAlQura); islamic.timeZone = .current
        let western = islamic.westernMonths
        let now = TestStore.date(2026, 12, 28)
        let month = ReportWindow.resolve(period: .allTime, month: 11, year: 2026, now: now, calendar: islamic)
        #expect(month.interval == western.dateInterval(of: .month, for: TestStore.date(2026, 11, 15)))
        let year = ReportWindow.resolve(period: .allTime, month: 0, year: 2025, now: now, calendar: islamic)
        #expect(year.interval == western.dateInterval(of: .year, for: TestStore.date(2025, 6, 1)))
    }

    /// A summer rate runs June to September whatever calendar the device uses.
    @Test func rateSeasonsAreWesternOnOtherCalendars() {
        var islamic = Calendar(identifier: .islamicUmmAlQura); islamic.timeZone = .current
        var plan = RatePlan(name: "Summer")
        plan.seasonStartMonth = 6; plan.seasonEndMonth = 9
        #expect(plan.isActive(on: TestStore.date(2026, 7, 15), calendar: islamic))
        #expect(!plan.isActive(on: TestStore.date(2026, 12, 15), calendar: islamic))
    }

    @Test("A named month beats the period, and a month still ahead means last year")
    func monthWindow() throws {
        let now = TestStore.date(2026, 12, 6)
        let november = ReportWindow.resolve(period: .allTime, month: 11, year: 0, now: now, calendar: calendar)
        #expect(november.interval?.start == TestStore.date(2026, 11, 1, hour: 0))
        #expect(november.interval?.end == TestStore.date(2026, 12, 1, hour: 0))
        // "In March" asked in December with no year: March 2026 has passed, so this year.
        let march = ReportWindow.resolve(period: .allTime, month: 3, year: 0, now: TestStore.date(2026, 1, 15), calendar: calendar)
        #expect(march.interval?.start == TestStore.date(2025, 3, 1, hour: 0))
        let explicit = ReportWindow.resolve(period: .thisMonth, month: 7, year: 2024, now: now, calendar: calendar)
        #expect(explicit.interval?.start == TestStore.date(2024, 7, 1, hour: 0))
        #expect(explicit.interval?.end == TestStore.date(2024, 8, 1, hour: 0))
        let year = ReportWindow.resolve(period: .thisMonth, month: 0, year: 2025, now: now, calendar: calendar)
        #expect(year.interval?.start == TestStore.date(2025, 1, 1, hour: 0))
        #expect(year.label == "2025")
        let fallback = ReportWindow.resolve(period: .lastMonth, month: 0, year: 0, now: now, calendar: calendar)
        #expect(fallback.interval == ReportPeriod.lastMonth.dateInterval(now: now, calendar: calendar))
    }
}
