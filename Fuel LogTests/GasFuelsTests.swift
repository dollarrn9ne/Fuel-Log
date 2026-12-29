//
//  GasFuelsTests.swift
//  Fuel LogTests
//
//  LPG, natural gas and cars with a second tank.
//

import Testing
import Foundation
import CoreData
import FuelLogShared
@testable import Fuel_Log

@MainActor
struct GasFuelsTests {
    private func day(_ offset: Int) -> Date { TestStore.date(2026, 1, 1).addingTimeInterval(Double(offset) * 86_400) }

    private func twoTankCar(in context: NSManagedObjectContext) -> Vehicle {
        let car = Vehicle(name: "Dacia", odometerUnit: .kilometers, fuelUnit: .liters, efficiencyUnit: .l100km, tankCapacity: 50)
        context.insert(car)
        car.secondFuel = .lpg
        car.secondTankCapacity = 32
        return car
    }

    @Test("Each fuel of a two-tank car is measured only on stretches driven on it")
    func twoTankEconomy() throws {
        let context = try TestStore.makeContext()
        let car = twoTankCar(in: context)
        car.addFillUp(in: context, date: day(0), odometer: 1_000, volume: 30, grade: .lpg)
        car.addFillUp(in: context, date: day(5), odometer: 1_300, volume: 30, grade: .lpg)
        // Some of these 500 km were on petrol: neither fuel may claim them.
        car.addFillUp(in: context, date: day(10), odometer: 1_600, volume: 40, grade: .regular)
        let afterSwitch = car.addFillUp(in: context, date: day(15), odometer: 1_800, volume: 20, grade: .lpg)
        car.addFillUp(in: context, date: day(20), odometer: 2_100, volume: 33, grade: .lpg)

        #expect(abs((car.averageEfficiency(forGradeNamed: "LPG") ?? 0) - 63.0 / 600 * 100) < 0.001)
        #expect(car.averageEfficiency(forGradeNamed: "Regular") == nil)
        #expect(car.segmentEfficiencies()[afterSwitch.id] == nil)
        #expect(car.segmentEfficiencies().count == 2)
    }

    @Test("A full tank is judged against its own tank")
    func tankSizes() throws {
        let context = try TestStore.makeContext()
        let car = twoTankCar(in: context)
        #expect(car.usualFullTankVolume() == 50)
        #expect(car.usualFullTankVolume(secondFuel: true) == 32)
        #expect(car.isSuspiciouslySmallFullTank(volume: 28))
        #expect(!car.isSuspiciouslySmallFullTank(volume: 28, secondFuel: true))
        car.fuelType = .diesel
        #expect(car.secondFuel == nil, "only petrol cars have a second tank")
    }

    @Test("Natural gas is measured by weight or by volume, and isn't hydrogen")
    func naturalGas() throws {
        let context = try TestStore.makeContext()
        let car = Vehicle(name: "Panda", fuelType: .cng, odometerUnit: .kilometers, fuelUnit: .kilograms, efficiencyUnit: .kg100km)
        context.insert(car)
        let first = car.addFillUp(in: context, date: day(0), odometer: 0, volume: 10)
        car.addFillUp(in: context, date: day(5), odometer: 300, volume: 12)
        #expect(abs((car.averageEfficiency ?? 0) - 4) < 0.001)
        #expect(first.effectiveGrade == .cng)
        let carbon = CarbonInsights(fillUps: car.fillUps ?? [], fuelType: .cng, gridGramsPerKWh: 0)
        #expect(carbon.hydrogenKg == 0)
        #expect(abs(carbon.fuelKg - 22 * CarbonFactors.cngKgPerKg) < 0.001)

        #expect(EfficiencyConverter.convert(distance: 150, odometerUnit: .kilometers, volume: 10, fuelUnit: .cubicMeters, to: .kmPerCubicMeter).rounded() == 15)
        for unit in FuelUnit.naturalGasUnits {
            #expect(EfficiencyUnit.options(for: unit.energyKind).contains(EfficiencyUnit.defaultUnit(for: unit.energyKind, odometerUnit: .miles)))
        }
    }

    @Test("Hydrogen by the kilogram still has no grade")
    func hydrogenKeepsNoGrade() throws {
        let context = try TestStore.makeContext()
        let car = Vehicle(name: "Mirai", fuelType: .hydrogen, fuelUnit: .kilograms, efficiencyUnit: .miPerKg)
        context.insert(car)
        #expect(car.addFillUp(in: context, date: day(0), odometer: 0, volume: 5).effectiveGrade == nil)
    }
}
