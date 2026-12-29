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
        car.fuelType = .electric
        #expect(car.secondFuel == nil, "an EV has no second tank")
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

    @Test("The trip calculator counts L/100 km the right way round and fills in each energy", arguments: [
        (EfficiencyUnit.mpgUS, OdometerUnit.miles, FuelUnit.gallons, 300.0, 30.0, 10.0),
        (.l100km, .kilometers, .liters, 300, 6, 18),
        (.l100km, .miles, .gallons, 100, 6, 2.5508),
        (.kmPerKWh, .kilometers, .kwh, 300, 6, 50),
        (.kg100km, .kilometers, .kilograms, 200, 4, 8),
    ])
    func tripAmount(unit: EfficiencyUnit, odometer: OdometerUnit, fuel: FuelUnit, distance: Double, economy: Double, expected: Double) {
        let energy = TripEnergy(kind: .main, title: "", fuelUnit: fuel, efficiencyUnit: unit)
        #expect(abs(energy.amount(distance: distance, odometerUnit: odometer, efficiency: economy) - expected) < 0.01)
    }

    @Test("Each vehicle gets its own choices, and a plug-in with LPG keeps them apart")
    func tripEnergies() throws {
        let context = try TestStore.makeContext()
        let car = Vehicle(name: "Prius", fuelType: .plugInHybrid)
        context.insert(car)
        #expect(TripEnergy.options(for: car).map(\.kind) == [.main, .electricity])
        car.secondFuel = .lpg
        car.addFillUp(in: context, date: day(0), odometer: 1_000, volume: 8, price: 2, grade: .lpg)
        // A charge between two LPG tanks isn't a change of tank.
        context.insert(FillUp(date: day(2), odometer: 1_100, volume: 7, pricePerUnit: 0.2, unit: .kwh, vehicle: car))
        car.addFillUp(in: context, date: day(4), odometer: 1_300, volume: 10, price: 2.5, grade: .lpg)
        let options = TripEnergy.options(for: car)
        #expect(options.map(\.kind) == [.asLogged, .main, .second, .electricity])
        #expect(options[2].averageEfficiency(of: car) == 30)
        #expect(options[2].lastPrice(of: car) == 2.5)
        #expect(options[1].averageEfficiency(of: car) == nil)
        #expect(options[3].lastPrice(of: car) == 0.2)

        let ev = Vehicle(name: "Model 3", fuelType: .electric, fuelUnit: .kwh, efficiencyUnit: .miPerKWh)
        context.insert(ev)
        #expect(TripEnergy.options(for: ev).map(\.kind) == [.electricity])
    }
}
