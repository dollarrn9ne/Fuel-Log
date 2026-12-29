//
//  HydrogenAndRangeExtenderTests.swift
//  Fuel LogTests
//
//  Hydrogen fuel-cell cars fill by the kilogram and need their own
//  efficiency units; range extenders charge and fill on one vehicle like a
//  plug-in hybrid. These pin the energy-kind rule (efficiency only ever mixes
//  fill-ups of the kind its unit measures), the hydrogen conversions, and the
//  type helpers the rest of the app branches on.
//

import Testing
import Foundation
import CoreData
import FuelLogShared

@MainActor
struct HydrogenAndRangeExtenderTests {

    @Test("Hydrogen efficiency converts to mi/kg, km/kg and kg/100 km")
    func hydrogenConversions() {
        // 300 miles on 5 kg of hydrogen.
        let perKgMiles = EfficiencyConverter.convert(distance: 300, odometerUnit: .miles, volume: 5, fuelUnit: .kilograms, to: .miPerKg)
        #expect(abs(perKgMiles - 60) < 0.001)
        let perKgKm = EfficiencyConverter.convert(distance: 300, odometerUnit: .miles, volume: 5, fuelUnit: .kilograms, to: .kmPerKg)
        #expect(abs(perKgKm - 60 * 1.609344) < 0.01)
        // 500 km on 5 kg is 1 kg/100 km.
        let per100 = EfficiencyConverter.convert(distance: 500, odometerUnit: .kilometers, volume: 5, fuelUnit: .kilograms, to: .kg100km)
        #expect(abs(per100 - 1.0) < 0.001)
        #expect(EfficiencyUnit.kg100km.lowerIsBetter)
        #expect(EfficiencyUnit.l100km.lowerIsBetter)
        #expect(!EfficiencyUnit.miPerKg.lowerIsBetter)
    }

    @Test("A hydrogen car's average comes from its kilogram fills")
    func hydrogenAverage() throws {
        let context = try TestStore.makeContext()
        let mirai = Vehicle(name: "Mirai", fuelType: .hydrogen, fuelUnit: .kilograms, efficiencyUnit: .miPerKg)
        context.insert(mirai)
        mirai.addFillUp(in: context, date: TestStore.date(2026, 4, 1), odometer: 1_000, volume: 5, price: 36)
        mirai.addFillUp(in: context, date: TestStore.date(2026, 4, 8), odometer: 1_330, volume: 5.5, price: 36)
        mirai.addFillUp(in: context, date: TestStore.date(2026, 4, 15), odometer: 1_640, volume: 5, price: 36)
        // 640 miles on 10.5 kg.
        let average = try #require(mirai.averageEfficiency)
        #expect(abs(average - 640 / 10.5) < 0.001)
        let segments = mirai.segmentEfficiencies()
        #expect(segments.count == 2)
        // No fuel grade for hydrogen.
        #expect((mirai.fillUps ?? []).allSatisfy { $0.effectiveGrade == nil })
    }

    @Test("A range extender keeps charges out of its MPG and fuel out of its mi/kWh")
    func rangeExtenderKeepsEnergyKindsApart() throws {
        let context = try TestStore.makeContext()
        let i3 = Vehicle(name: "i3 REx", fuelType: .rangeExtender, fuelUnit: .gallons, efficiencyUnit: .mpgUS)
        context.insert(i3)
        i3.addFillUp(in: context, date: TestStore.date(2026, 5, 1), odometer: 2_000, volume: 2)
        _ = FillUp(date: TestStore.date(2026, 5, 3), odometer: 2_080, volume: 30, pricePerUnit: 0.2, unit: .kwh, vehicle: i3)
        _ = FillUp(date: TestStore.date(2026, 5, 6), odometer: 2_200, volume: 33, pricePerUnit: 0.2, unit: .kwh, vehicle: i3)
        i3.addFillUp(in: context, date: TestStore.date(2026, 5, 10), odometer: 2_400, volume: 2)
        // 400 miles between full tanks on 2 gallons, whatever was charged.
        let mpg = try #require(i3.averageEfficiency)
        #expect(abs(mpg - 200) < 0.001)

        i3.efficiencyUnit = .miPerKWh
        // Charges only: 120 miles on the closing 33 kWh.
        let miPerKWh = try #require(i3.averageEfficiency)
        #expect(abs(miPerKWh - 120.0 / 33.0) < 0.001)
    }

    @Test("The dashboard cost totals the energy its efficiency measures, else what was logged")
    func headlineCostSplitsFuelAndCharging() throws {
        let context = try TestStore.makeContext()
        let i3 = Vehicle(name: "i3 REx", fuelType: .rangeExtender, fuelUnit: .gallons, efficiencyUnit: .miPerKWh)
        context.insert(i3)
        // Only fuel so far: a charge-measured car still shows its fuel cost.
        i3.addFillUp(in: context, date: TestStore.date(2026, 5, 1), odometer: 2_000, volume: 2, price: 4)
        #expect(i3.headlineCostKind == .liquidFuel)
        #expect(abs(i3.headlineCost - 8) < 0.001)
        // Once charged, it shows charging only.
        _ = FillUp(date: TestStore.date(2026, 5, 3), odometer: 2_080, volume: 30, pricePerUnit: 0.2, unit: .kwh, vehicle: i3)
        #expect(i3.headlineCostKind == .electricity)
        #expect(abs(i3.headlineCost - 6) < 0.001)
        #expect(abs(i3.totalCost(of: .liquidFuel) - 8) < 0.001)
        // A petrol car is unaffected.
        let car = Vehicle(name: "Car")
        context.insert(car)
        car.addFillUp(in: context, date: TestStore.date(2026, 5, 1), odometer: 100, volume: 10, price: 3)
        #expect(abs(car.headlineCost - car.totalFuelCost) < 0.001)
    }

    @Test("Type helpers: who charges, who has oil, which unit is fixed")
    func typeHelpers() {
        #expect(FuelType.rangeExtender.canCharge)
        #expect(FuelType.rangeExtender.logsFuelAndCharging)
        #expect(FuelType.rangeExtender.hasEngineOil)
        #expect(FuelType.rangeExtender.availableGrades == FuelType.gas.availableGrades)
        #expect(FuelType.rangeExtender.fixedFuelUnit == nil)

        #expect(!FuelType.hydrogen.canCharge)
        #expect(!FuelType.hydrogen.hasEngineOil)
        #expect(FuelType.hydrogen.availableGrades.isEmpty)
        #expect(FuelType.hydrogen.fixedFuelUnit == .kilograms)
        #expect(FuelType.electric.fixedFuelUnit == .kwh)

        #expect(EfficiencyUnit.options(for: .hydrogen) == [.miPerKg, .kmPerKg, .kg100km])
        #expect(EfficiencyUnit.defaultUnit(for: .hydrogen, odometerUnit: .kilometers) == .kmPerKg)
        #expect(EfficiencyUnit.defaultUnit(for: .electricity, odometerUnit: .miles) == .miPerKWh)
        #expect(FuelUnit.liquidUnits == [.gallons, .liters])
        #expect(BudgetKind.kinds(for: .rangeExtender) == [.fuel, .charging])
        #expect(BudgetKind.kinds(for: .hydrogen) == [.fuel])
    }

    @Test("A hydrogen car's primary service is an inspection, not an oil change")
    func hydrogenMaintenance() {
        let mirai = Vehicle(name: "Mirai", fuelType: .hydrogen, fuelUnit: .kilograms, efficiencyUnit: .miPerKg)
        #expect(mirai.primaryMaintenanceSchedule.serviceType == .general)
        let volt = Vehicle(name: "Volt", fuelType: .rangeExtender)
        #expect(volt.primaryMaintenanceSchedule.serviceType == .oilChange)
    }

    @Test("Hydrogen CO₂ counts production per kilogram and stays out of the litres")
    func hydrogenCarbon() throws {
        let context = try TestStore.makeContext()
        let mirai = Vehicle(name: "Mirai", fuelType: .hydrogen, fuelUnit: .kilograms, efficiencyUnit: .kmPerKg)
        context.insert(mirai)
        mirai.addFillUp(in: context, date: TestStore.date(2026, 6, 2), odometer: 500, volume: 4)
        let insights = CarbonInsights(fillUps: mirai.fillUps ?? [], fuelType: .hydrogen, gridGramsPerKWh: 400)
        #expect(abs(insights.fuelKg - 4 * CarbonFactors.hydrogenKgPerKg) < 0.001)
        #expect(insights.hydrogenKg == 4)
        #expect(insights.fuelLitres == 0)
        #expect(insights.electricKg == 0)
    }

    @Test("Stored raw values are the public contract and never change")
    func rawValues() {
        #expect(FuelType.hydrogen.rawValue == "Hydrogen (FCEV)")
        #expect(FuelType.rangeExtender.rawValue == "Range Extender (EREV)")
        #expect(FuelUnit.kilograms.rawValue == "kg")
        #expect(EfficiencyUnit.miPerKg.rawValue == "mi/kg")
        #expect(EfficiencyUnit.kmPerKg.rawValue == "km/kg")
        #expect(EfficiencyUnit.kg100km.rawValue == "kg/100 km")
        // Older stored values still decode exactly as before.
        #expect(FuelType(rawValue: "Plug-In Hybrid (PHEV)") == .plugInHybrid)
        #expect(FuelUnit(rawValue: "kWh") == .kwh)
    }
}
