//
//  OdometerAndTiresTests.swift
//  Fuel LogTests
//
//  A replaced odometer, and tire sets that count their own distance.
//

import Testing
import Foundation
import CoreData
import FuelLogShared
@testable import Fuel_Log

@MainActor
struct OdometerAndTiresTests {
    private func day(_ month: Int, _ day: Int) -> Date {
        Calendar.current.date(from: Calendar.current.dateComponents([.year, .month, .day, .hour], from: Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: month, day: day, hour: 12))!))!
    }

    @Test("Readings off a new odometer become the car's true total, and back")
    func conversion() throws {
        let context = try TestStore.makeContext()
        let car = Vehicle(name: "Car")
        context.insert(car)
        #expect(car.totalOdometer(500, on: day(5, 1)) == 500)
        car.replaceOdometer(old: 120_000, new: 10, on: day(4, 10))
        #expect(car.totalOdometer(500, on: day(5, 1)) == 120_490)
        #expect(car.dashboardOdometer(120_490, on: day(5, 1)) == 500)
        #expect(car.totalOdometer(119_000, on: day(3, 1)) == 119_000, "before the swap nothing changes")
        #expect(car.totalOdometer(120_000, on: day(4, 10)) == 120_000, "the old odometer's last reading on the day itself")
        #expect(car.totalOdometer(12, on: day(4, 10)) == 120_002)
        #expect(car.dashboardOdometer(120_000, on: day(4, 10)) == 120_000)
        #expect(car.totalOdometer(nil, on: day(5, 1)) == nil)
    }

    @Test("Logs already entered with the new odometer are raised once")
    func existingLogs() throws {
        let context = try TestStore.makeContext()
        let car = Vehicle(name: "Car")
        context.insert(car)
        let before = car.addFillUp(in: context, date: day(4, 1), odometer: 119_700, volume: 10)
        let after = car.addFillUp(in: context, date: day(4, 20), odometer: 0, volume: 10)
        let later = car.addFillUp(in: context, date: day(5, 1), odometer: 300, volume: 10)
        car.replaceOdometer(old: 120_000, new: 0, on: day(4, 10))
        #expect([before, after, later].map(\.odometer) == [119_700, 120_000, 120_300])
        #expect(abs((car.averageEfficiency ?? 0) - 30) < 0.001)
        // Correcting the swap later doesn't raise them again.
        car.replaceOdometer(old: 120_000, new: 0, on: day(4, 11))
        #expect(later.odometer == 120_300)
    }

    @Test("Each tire set counts only the distance it was on the car")
    func tireDistance() throws {
        let context = try TestStore.makeContext()
        let car = Vehicle(name: "Car")
        context.insert(car)
        let summer = VehicleTireSet(kind: .summer, vehicle: car), winter = VehicleTireSet(kind: .winter, name: "Nokian", vehicle: car)
        context.insert(summer); context.insert(winter)
        summer.earlierDistance = 5_000
        car.swapTires(to: summer, on: day(4, 1), odometer: 10_000)
        car.addFillUp(in: context, date: day(6, 1), odometer: 14_000, volume: 10)
        #expect(summer.distance == 9_000)
        #expect(car.mountedTireSet === summer)

        car.swapTires(to: winter, on: day(11, 1), odometer: 16_000)
        car.addFillUp(in: context, date: day(12, 1), odometer: 17_500, volume: 10)
        #expect(summer.distance == 11_000 && !summer.isMounted)
        #expect(winter.distance == 1_500 && winter.title == "Nokian")

        car.swapTires(to: summer, on: day(12, 20), odometer: 18_000)
        #expect(summer.mounts.count == 2)
        car.swapTires(to: nil, on: day(12, 21), odometer: 18_100)
        #expect(car.mountedTireSet == nil && summer.distance == 11_100)
        try context.save()
        context.delete(car)
        try context.save()
        #expect(try context.count(of: VehicleTireSet.self) == 0)
    }

    @Test("Backup keeps tires, PDFs, the second tank and the replaced odometer")
    func backup() throws {
        let source = try TestStore.makeContext()
        let car = Vehicle(name: "Car")
        source.insert(car)
        car.secondFuel = .cng; car.secondFuelUnit = .cubicMeters; car.secondTankCapacity = 15
        car.addFillUp(in: source, date: day(1, 1), odometer: 900, volume: 10).pdfData = Data([1])
        let service = ServiceRecord(date: day(1, 2), odometer: 910, type: .tires, cost: 80, vehicle: car)
        service.pdfData = Data([2]); source.insert(service)
        let document = VehicleDocument(kind: .insurance, expiryDate: day(12, 1), vehicle: car)
        document.pdfData = Data([3]); source.insert(document)
        let expense = VehicleExpense(date: day(1, 3), amount: 5, category: .tolls, vehicle: car)
        expense.pdfData = Data([4]); source.insert(expense)
        let tires = VehicleTireSet(kind: .winter, vehicle: car)
        source.insert(tires)
        tires.size = "205/55 R16"; tires.isRetired = true
        tires.mounts = [.init(mountedOn: day(1, 1), mountedAt: 100, removedOn: day(3, 1), removedAt: 900)]
        car.replaceOdometer(old: 1_000, new: 5, on: day(6, 1))
        try source.save()

        let target = try TestStore.makeContext()
        _ = try FullBackup.restore(from: FullBackup.exportData(context: source), context: target)
        let restored = try #require(try target.fetch(Vehicle.self).first)
        #expect(restored.secondFuel == .cng && restored.secondFuelUnit == .cubicMeters && restored.secondTankCapacity == 15)
        #expect(restored.odometerOffset == 995 && restored.odometerReplacedOn == day(6, 1))
        #expect(restored.fillUps?.first?.pdfData == Data([1]) && restored.services?.first?.pdfData == Data([2]))
        #expect(restored.documents?.first?.pdfData == Data([3]) && restored.expenses?.first?.pdfData == Data([4]))
        let set = try #require(restored.tireSets?.first)
        #expect(set.kind == .winter && set.size == "205/55 R16" && set.isRetired && set.distance == 800)
    }
}
