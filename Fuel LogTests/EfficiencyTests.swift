//
//  EfficiencyTests.swift
//  Fuel LogTests
//
//  The average-efficiency maths lives in Vehicle.averageEfficiency and is
//  mirrored by the widget snapshot and the Charts screen, so these pin down
//  the canonical behaviour: full-tank segments, partial fills rolled into
//  the next full tank, grade filtering and unit conversion.
//

import Testing
import Foundation
import CoreData
import FuelLogShared
@testable import Fuel_Log

@MainActor
struct EfficiencyTests {
    @Test("Switching a car from gallons to liters keeps its economy and its log")
    func unitSwitchKeepsEconomy() throws {
        let context = try TestStore.makeContext()
        let car = Vehicle(name: "Car")
        context.insert(car)
        car.addFillUp(in: context, date: TestStore.date(2026, 1, 1), odometer: 1_000, volume: 10)
        let second = car.addFillUp(in: context, date: TestStore.date(2026, 1, 8), odometer: 1_300, volume: 10, price: 4)
        #expect(abs((car.averageEfficiency ?? 0) - 30) < 0.001)

        car.fuelUnit = .liters
        car.efficiencyUnit = .l100km
        #expect(abs((car.averageEfficiency ?? 0) - 7.84) < 0.01)
        #expect(abs((car.segmentEfficiencies()[second.id] ?? 0) - 7.84) < 0.01)
        #expect(abs(second.pricePerUnit(in: .liters) - 1.0567) < 0.001)
        #expect(second.volume == 10, "the log itself stays as entered")
        #expect(FuelUnit.kwh.text(for: 75, locale: Locale(identifier: "en_US")) == "75 kWh")
    }


    @Test("A partial fill is rolled into the next full tank, not measured on its own")
    func partialFillRollsIntoNextSegment() throws {
        let context = try TestStore.makeContext()
        let car = Vehicle(name: "Test")
        context.insert(car)
        func d(_ y: Int, _ m: Int, _ day: Int) -> Date { TestStore.date(y, m, day) }
        car.addFillUp(in: context, date: d(2026, 1, 1), odometer: 1000, volume: 10)                 // opens the window
        car.addFillUp(in: context, date: d(2026, 1, 8), odometer: 1150, volume: 5, full: false)    // partial
        car.addFillUp(in: context, date: d(2026, 1, 15), odometer: 1300, volume: 7)                // closes it

        // 300 miles on 5 + 7 = 12 gallons. A naive per-fill figure would
        // give 150/5 = 30 and 150/7 = 21.4 instead.
        let mpg = try #require(car.averageEfficiency)
        #expect(abs(mpg - 25.0) < 0.001)
    }

    @Test("The opening fill-up's fuel is never counted")
    func openingFuelExcluded() throws {
        let context = try TestStore.makeContext()
        let car = Vehicle(name: "Test")
        context.insert(car)
        func d(_ y: Int, _ m: Int, _ day: Int) -> Date { TestStore.date(y, m, day) }
        car.addFillUp(in: context, date: d(2026, 2, 1), odometer: 5000, volume: 12)
        car.addFillUp(in: context, date: d(2026, 2, 10), odometer: 5300, volume: 10)
        car.addFillUp(in: context, date: d(2026, 2, 20), odometer: 5600, volume: 10)
        // 600 miles on the two closing tanks (20 gal) = 30, not 600/32.
        let mpg = try #require(car.averageEfficiency)
        #expect(abs(mpg - 30.0) < 0.001)
    }

    @Test("Fewer than two usable fill-ups gives no figure")
    func needsTwoFillUps() throws {
        let context = try TestStore.makeContext()
        let car = Vehicle(name: "Test")
        context.insert(car)
        #expect(car.averageEfficiency == nil)
        car.addFillUp(in: context, date: TestStore.date(2026, 3, 1), odometer: 100, volume: 8)
        #expect(car.averageEfficiency == nil)
    }

    @Test("Grade filter measures only segments filled entirely with that grade")
    func gradeFilter() throws {
        let context = try TestStore.makeContext()
        let car = Vehicle(name: "Flex")
        context.insert(car)
        func d(_ y: Int, _ m: Int, _ day: Int) -> Date { TestStore.date(y, m, day) }
        car.addFillUp(in: context, date: d(2026, 4, 1), odometer: 1000, volume: 10, grade: .regular)
        car.addFillUp(in: context, date: d(2026, 4, 8), odometer: 1300, volume: 10, grade: .regular)   // 30 mpg on Regular
        car.addFillUp(in: context, date: d(2026, 4, 15), odometer: 1500, volume: 10, grade: .e85)      // 20 mpg on E85
        car.addFillUp(in: context, date: d(2026, 4, 22), odometer: 1700, volume: 8, grade: .regular)   // 25 mpg on Regular

        let regular = try #require(car.averageEfficiency(forGradeNamed: FuelGrade.regular.rawValue))
        #expect(abs(regular - (500.0 / 18.0)) < 0.001)
        let e85 = try #require(car.averageEfficiency(forGradeNamed: FuelGrade.e85.rawValue))
        #expect(abs(e85 - 20.0) < 0.001)
        let all = try #require(car.averageEfficiency)
        #expect(abs(all - (700.0 / 28.0)) < 0.001)
    }

    @Test("Metric vehicles report in their own unit")
    func metricUnits() throws {
        let context = try TestStore.makeContext()
        let car = Vehicle(name: "Metric", odometerUnit: .kilometers, fuelUnit: .liters, efficiencyUnit: .l100km)
        context.insert(car)
        func d(_ y: Int, _ m: Int, _ day: Int) -> Date { TestStore.date(y, m, day) }
        car.addFillUp(in: context, date: d(2026, 5, 1), odometer: 10_000, volume: 40)
        car.addFillUp(in: context, date: d(2026, 5, 9), odometer: 10_500, volume: 35)
        // 35 L over 500 km = 7.0 L/100 km
        let value = try #require(car.averageEfficiency)
        #expect(abs(value - 7.0) < 0.001)
    }
}

@MainActor
struct EfficiencyConverterTests {
    @Test func milesPerUSGallon() {
        #expect(abs(EfficiencyConverter.convert(distance: 300, odometerUnit: .miles, volume: 12, fuelUnit: .gallons, to: .mpgUS) - 25) < 0.0001)
    }
    @Test func milesPerImperialGallon() {
        let value = EfficiencyConverter.convert(distance: 300, odometerUnit: .miles, volume: 12, fuelUnit: .gallons, to: .mpgUK)
        #expect(abs(value - 25 / 0.832674184) < 0.001)
    }
    @Test func litresPerHundredKilometres() {
        #expect(abs(EfficiencyConverter.convert(distance: 100, odometerUnit: .kilometers, volume: 8, fuelUnit: .liters, to: .l100km) - 8) < 0.0001)
    }
    @Test func kilometresPerLitre() {
        #expect(abs(EfficiencyConverter.convert(distance: 100, odometerUnit: .kilometers, volume: 8, fuelUnit: .liters, to: .kmPerLitre) - 12.5) < 0.0001)
    }
    @Test func mixedUnitsConvertBothSides() {
        // 100 miles on 20 litres -> mpg(US): 100 / (20 * 0.264172)
        let value = EfficiencyConverter.convert(distance: 100, odometerUnit: .miles, volume: 20, fuelUnit: .liters, to: .mpgUS)
        #expect(abs(value - 100 / (20 * 0.264172)) < 0.001)
    }
    @Test func electricPerKWh() {
        #expect(abs(EfficiencyConverter.convert(distance: 120, odometerUnit: .miles, volume: 30, fuelUnit: .kwh, to: .miPerKWh) - 4) < 0.0001)
    }
}
