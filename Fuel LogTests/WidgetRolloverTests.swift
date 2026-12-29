//
//  WidgetRolloverTests.swift
//  Fuel LogTests
//
//  Widget and complication snapshots are only rewritten when the app runs, so
//  after the 1st they must stop presenting last month's spend as this month's.
//

import Testing
import Foundation
import FuelLogShared

@MainActor
struct WidgetRolloverTests {

    private func vehicle(monthStart: Date?) -> FuelLogWidgetVehicle {
        FuelLogWidgetVehicle(
            id: UUID(), name: "Car", make: "", model: "", odometerUnitRaw: "mi", fuelUnitRaw: "gal",
            efficiencyUnitRaw: "MPG (US)", currencyRaw: "USD", isElectric: false, lastOdometer: nil,
            averageEfficiency: nil, thisMonthSpend: 180, lastFillUpDate: nil, isMaintenanceDue: false,
            maintenanceNextDate: nil, maintenanceRemainingDistance: nil, maintenanceInterval: 5000,
            maintenanceIntervalMonths: 6, thisYearFuelSpend: 900, thisYearServiceSpend: 100,
            monthlyBudget: 200, thisMonthFuelSpend: 180, spendMonthStart: monthStart
        )
    }

    @Test("A snapshot from last month shows nothing spent this month")
    func monthRollover() {
        let december = TestStore.date(2026, 12, 1)
        let v = vehicle(monthStart: december)
        #expect(v.monthSpend(now: TestStore.date(2026, 12, 20)) == 180)
        #expect(v.monthSpend(now: TestStore.date(2027, 1, 1)) == 0)
        #expect(v.budgetProgresses(now: TestStore.date(2027, 1, 2)).first?.spent == 0)
        #expect(v.budgetProgresses(now: TestStore.date(2026, 12, 20)).first?.spent == 180)
        #expect(v.yearFuelSpend(now: TestStore.date(2026, 12, 31)) == 900)
        #expect(v.yearFuelSpend(now: TestStore.date(2027, 1, 1)) == 0)
    }

    @Test("Snapshots without a month stamp keep their figures")
    func olderSnapshots() {
        let v = vehicle(monthStart: nil)
        #expect(v.monthSpend(now: TestStore.date(2030, 1, 1)) == 180)
    }

    @Test("Complications zero last month's spend and mark a passed service due")
    func complicationRollover() {
        let snapshot = WatchComplicationSnapshot(
            vehicleName: "Car", currencyCode: "USD", isElectric: false, efficiency: nil, efficiencyUnit: "MPG",
            recentEfficiencies: [], monthSpend: 180, serviceName: "Oil Change", serviceRemainingDistance: nil,
            distanceUnit: "mi", serviceDueDate: TestStore.date(2027, 1, 5), serviceIsDue: false,
            serviceProgress: nil, updated: TestStore.date(2026, 12, 20)
        )
        let sameMonth = snapshot.current(at: TestStore.date(2026, 12, 28))
        #expect(sameMonth.monthSpend == 180)
        #expect(!sameMonth.serviceIsDue)
        let nextMonth = snapshot.current(at: TestStore.date(2027, 1, 6))
        #expect(nextMonth.monthSpend == 0)
        #expect(nextMonth.serviceIsDue)
    }
}
