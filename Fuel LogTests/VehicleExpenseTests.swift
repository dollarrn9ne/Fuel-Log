//
//  VehicleExpenseTests.swift
//  Fuel LogTests
//
//  Costs besides fuel and services, missed fill-ups and mileage rates.
//

import Testing
import Foundation
import CoreData
import FuelLogShared
@testable import Fuel_Log

@MainActor
struct VehicleExpenseTests {
    /// Dates in the device's zone, which is where payments are counted.
    private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        Calendar(identifier: .gregorian).date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    private func parts(_ dates: [Date]) -> [[Int]] {
        dates.map { let c = Calendar(identifier: .gregorian).dateComponents([.month, .day], from: $0); return [c.month!, c.day!] }
    }

    @Test("A monthly cost on the 31st falls on each month's last day and comes back to the 31st")
    func monthEnds() {
        let expense = VehicleExpense(date: day(2026, 1, 31), amount: 120, category: .insurance, repeats: .monthly)
        let now = day(2026, 4, 30)
        #expect(parts(expense.paymentDates(now: now)) == [[1, 31], [2, 28], [3, 31], [4, 30]])
        #expect(expense.total(now: now) == 480)
        #expect(expense.nextPayment(after: now).map { parts([$0]) } == [[5, 31]])
    }

    @Test("Only payments inside the interval, before the end date and up to now count", arguments: [
        (ExpenseRepeat.monthly, 6), (.quarterly, 2), (.halfYearly, 1), (.yearly, 1),
    ])
    func repeats(kind: ExpenseRepeat, expected: Int) {
        let expense = VehicleExpense(date: day(2026, 1, 15), amount: 10, category: .finance, repeats: kind, repeatEndDate: day(2026, 6, 15))
        #expect(expense.paymentDates(now: day(2027, 6, 1)).count == expected, "the end date itself still counts")
        #expect(expense.nextPayment(after: day(2026, 6, 16)) == nil)
        let january = DateInterval(start: day(2026, 1, 1), end: day(2026, 2, 1))
        #expect(expense.total(in: january, now: day(2027, 6, 1)) == 10)
        #expect(expense.total(in: DateInterval(start: day(2025, 1, 1), end: day(2026, 1, 1)), now: day(2027, 6, 1)) == 0)
    }

    @Test("A vehicle adds up its expenses by category, and loses value")
    func vehicleTotals() throws {
        let context = try TestStore.makeContext()
        let car = Vehicle(name: "Car")
        context.insert(car)
        context.insert(VehicleExpense(date: day(2026, 3, 1), amount: 30, category: .parking, vehicle: car))
        context.insert(VehicleExpense(date: day(2026, 3, 2), amount: 15, category: .parking, vehicle: car))
        context.insert(VehicleExpense(date: day(2026, 1, 1), amount: 100, category: .insurance, repeats: .monthly, vehicle: car))
        try context.save()
        let now = day(2026, 3, 10)
        #expect(car.expenseCost(now: now) == 345)
        #expect(car.expenseCostByCategory(now: now).map(\.category) == [.insurance, .parking])
        #expect(car.depreciation == nil)
        car.purchasePrice = 30_000; car.currentValue = 22_500
        #expect(car.depreciation == 7_500)
        context.delete(car)
        try context.save()
        #expect(try context.count(of: VehicleExpense.self) == 0, "expenses go with their vehicle")
    }

    @Test("Economy isn't measured across a missed fill-up")
    func missedFillUp() throws {
        let context = try TestStore.makeContext()
        let car = Vehicle(name: "Car")
        context.insert(car)
        car.addFillUp(in: context, date: day(2026, 1, 1), odometer: 1_000, volume: 10)
        car.addFillUp(in: context, date: day(2026, 1, 8), odometer: 1_300, volume: 10)
        // 600 miles on 10 gallons: a tank in between was never logged.
        let afterGap = car.addFillUp(in: context, date: day(2026, 1, 22), odometer: 1_900, volume: 10)
        let last = car.addFillUp(in: context, date: day(2026, 1, 29), odometer: 2_200, volume: 10)
        #expect(abs((car.averageEfficiency ?? 0) - 40) < 0.01)
        afterGap.missedPrevious = true
        #expect(abs((car.averageEfficiency ?? 0) - 30) < 0.01)
        #expect(car.segmentEfficiencies()[afterGap.id] == nil)
        #expect(car.segmentEfficiencies()[last.id] != nil)
    }

    @Test("A trip is worth its distance times the rate, in the rate's own unit")
    func mileageRate() throws {
        let context = try TestStore.makeContext()
        let car = Vehicle(name: "Car")
        car.odometerUnit = .kilometers
        let work = TripCategory(name: "Work")
        context.insert(car); context.insert(work)
        let trip = Trip(name: "Client", startDate: day(2026, 1, 1), endDate: day(2026, 1, 2), vehicle: car)
        context.insert(trip)
        trip.category = work
        trip.startOdometer = 0; trip.endOdometer = 160.9344
        #expect(trip.mileageValue == nil)
        work.mileageRate = 0.7
        #expect(abs((trip.mileageValue ?? 0) - 70) < 0.001)
        work.mileageRateUnit = .kilometers
        #expect(abs((trip.mileageValue ?? 0) - 112.654) < 0.001)
    }

    @Test("Backup and restore keep the new fields")
    func backupRoundTrip() throws {
        let source = try TestStore.makeContext()
        let car = Vehicle(name: "Car")
        car.licensePlate = "7ABC123"
        source.insert(car)
        car.addFillUp(in: source, date: day(2026, 1, 1), odometer: 1_000, volume: 10).missedPrevious = true
        source.insert(VehicleExpense(date: day(2026, 1, 5), amount: 99.5, category: .insurance, name: "Policy", odometer: 1_010, repeats: .monthly, repeatEndDate: day(2026, 12, 5), receiptData: Data([1, 2]), vehicle: car))
        let work = TripCategory(name: "Work")
        work.mileageRate = 0.7
        work.mileageRateUnit = .kilometers
        source.insert(work)
        try source.save()

        let target = try TestStore.makeContext()
        _ = try FullBackup.restore(from: FullBackup.exportData(context: source), context: target)
        let restored = try #require(try target.fetch(Vehicle.self).first)
        #expect(restored.licensePlate == "7ABC123")
        #expect(restored.fillUps?.first?.missedPrevious == true)
        let expense = try #require(restored.expenses?.first)
        #expect(expense.amount == 99.5 && expense.category == .insurance && expense.name == "Policy" && expense.repeats == .monthly)
        #expect(expense.repeatEndDate == day(2026, 12, 5) && expense.receiptData == Data([1, 2]) && expense.odometer == 1_010)
        let category = try #require(try target.fetch(TripCategory.self).first { $0.name == "Work" })
        #expect(category.mileageRate == 0.7 && category.mileageRateUnit == .kilometers)
    }

    @Test("An expense line in the CSV reads back once, with its schedule")
    func csvRoundTrip() async throws {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        let expense = VehicleExpense(date: day(2026, 1, 5), amount: 42.5, category: .tolls, name: "Bridge, \"west\"", repeats: .monthly, repeatEndDate: day(2026, 6, 5))
        let data = "Vehicle,Record Type,Date,Odometer,Cost,Details,Location,Notes\n"
            + CSVImporter.exportRow(for: expense, vehicleName: "Car", dateFormatter: formatter)
        let context = try TestStore.makeContext()
        for _ in 0..<2 { _ = await CSVImporter().performImport(data: data, source: .none, modelContext: context) }
        let read = try context.fetch(VehicleExpense.self)
        #expect(read.count == 1, "importing the same file twice adds nothing")
        #expect(read.first?.name == "Bridge, \"west\"" && read.first?.amount == 42.5 && read.first?.category == .tolls)
        #expect(read.first?.repeats == .monthly && read.first?.repeatEndDate == day(2026, 6, 5))
        #expect(try context.count(of: GasLocation.self) == 0)
    }
}

@MainActor
struct OwnershipCostTests {
    private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        Calendar(identifier: .gregorian).date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    private func year(_ year: Int) -> DateInterval { DateInterval(start: day(year, 1, 1), end: day(year + 1, 1, 1)) }

    @Test("The total adds every kind of cost, and never a loan on top of the value lost")
    func total() throws {
        let context = try TestStore.makeContext()
        let car = Vehicle(name: "Car")
        context.insert(car)
        car.addFillUp(in: context, date: day(2025, 12, 1), odometer: 1_000, volume: 10, price: 3)
        car.addFillUp(in: context, date: day(2026, 6, 1), odometer: 2_000, volume: 10, price: 4)
        context.insert(VehicleExpense(date: day(2026, 1, 10), amount: 300, category: .finance, repeats: .monthly, repeatEndDate: day(2026, 3, 20), vehicle: car))
        context.insert(VehicleExpense(date: day(2026, 2, 1), amount: 60, category: .parking, vehicle: car))

        let now = day(2026, 7, 1)
        let withoutValue = OwnershipCost(vehicle: car, interval: year(2026), now: now)
        #expect(withoutValue.total == 40 + 900 + 60)
        #expect(withoutValue.skippedLoanPayments == 0)
        #expect(withoutValue.distance == 1_000, "measured from December's reading")
        #expect(withoutValue.perDistance == 1)
        #expect(withoutValue.items.map(\.kind) == [.expense(.finance), .expense(.parking), .fuel])

        car.purchasePrice = 20_000; car.currentValue = 18_000; car.purchaseDate = day(2025, 7, 1)
        let withValue = OwnershipCost(vehicle: car, interval: nil, now: now)
        #expect(withValue.skippedLoanPayments == 900)
        #expect(withValue.total == 70 + 60 + 2_000)
        // 181 of the 365 days since the purchase fall in 2026.
        let share = try #require(car.depreciation(in: year(2026), now: now))
        #expect(abs(share - 2_000 * 181 / 365) < 1)
    }

    @Test("A running year is compared with the same part of the other one")
    func comparableYears() throws {
        let calendar = Calendar(identifier: .gregorian)
        let this = try #require(calendar.dateInterval(of: .year, for: day(2026, 3, 1)))
        let last = try #require(calendar.dateInterval(of: .year, for: day(2025, 3, 1)))
        let part = YearReview.comparable(last, to: this, now: day(2026, 3, 1), calendar: calendar)
        #expect(part.start == last.start)
        #expect(calendar.dateComponents([.month, .day], from: part.end) == DateComponents(month: 3, day: 2))
        #expect(YearReview.comparable(last, to: this, now: day(2027, 3, 1), calendar: calendar) == last)
    }

    @Test("A year adds up its months, repeating costs included")
    func yearReview() throws {
        let context = try TestStore.makeContext()
        let car = Vehicle(name: "Car")
        context.insert(car)
        car.addFillUp(in: context, date: day(2026, 1, 5), odometer: 1_000, volume: 10, price: 4)
        car.addFillUp(in: context, date: day(2026, 2, 5), odometer: 1_300, volume: 10, price: 3)
        context.insert(VehicleExpense(date: day(2026, 1, 1), amount: 50, category: .insurance, repeats: .monthly, vehicle: car))
        let calendar = Calendar(identifier: .gregorian)
        let interval = try #require(calendar.dateInterval(of: .year, for: day(2026, 1, 1)))
        let review = YearReview(vehicle: car, interval: interval, includesServices: true, now: day(2026, 3, 15), calendar: calendar)
        #expect(review.monthlyCosts.count == 12)
        #expect(Array(review.monthlyCosts.prefix(4)) == [90, 80, 50, 0])
        #expect(review.total == 220)
        #expect(review.distance == 300)
        #expect(abs((review.efficiency ?? 0) - 30) < 0.01)
        #expect(review.cheapestFill?.pricePerUnit == 3)
    }

    @Test("The year's map has each place once, services when shown, and only that year")
    func yearMap() throws {
        let context = try TestStore.makeContext()
        let car = Vehicle(name: "Car")
        context.insert(car)
        let shell = GasLocation(name: "Shell", latitude: 37.4, longitude: -122), garage = GasLocation(name: "Garage", latitude: 37.3, longitude: -122), old = GasLocation(name: "Old", latitude: 36, longitude: -121)
        [shell, garage, old].forEach(context.insert)
        for month in 1...3 { context.insert(FillUp(date: TestStore.date(2026, month, 5), volume: 10, pricePerUnit: 4, vehicle: car, location: shell)) }
        context.insert(FillUp(date: TestStore.date(2026, 4, 5), volume: 10, pricePerUnit: 4, vehicle: car))
        context.insert(FillUp(date: TestStore.date(2025, 4, 5), volume: 10, pricePerUnit: 4, vehicle: car, location: old))
        context.insert(ServiceRecord(date: TestStore.date(2026, 5, 5), odometer: 1_000, type: .oilChange, cost: 50, vehicle: car, location: garage))
        let year = DateInterval(start: TestStore.date(2026, 1, 1, hour: 0), end: TestStore.date(2027, 1, 1, hour: 0))
        let review = YearReview(vehicle: car, interval: year, includesServices: true)
        #expect(review.mapEvents.count == 2 && review.stopsWithoutLocation == 1)
        #expect(YearReview(vehicle: car, interval: year, includesServices: false).mapEvents.count == 1)
    }
}
