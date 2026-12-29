//
//  CarbonEstimateTests.swift
//  Fuel LogTests
//
//  The CO₂ estimate: fuel factors by grade, the electricity side by grid
//  intensity, the monthly split, and the per-distance figure.
//

import Testing
import Foundation
import CoreData
import FuelLogShared

@MainActor
struct CarbonEstimateTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }

    @Test("Fuel factors follow the grade, then the vehicle's fuel type")
    func factors() {
        #expect(CarbonFactors.kgPerLitre(grade: .diesel, fuelType: .gas) == CarbonFactors.dieselKgPerLitre)
        #expect(CarbonFactors.kgPerLitre(grade: .premiumDiesel, fuelType: .gas) == CarbonFactors.dieselKgPerLitre)
        #expect(CarbonFactors.kgPerLitre(grade: .e85, fuelType: .gas) == CarbonFactors.e85KgPerLitre)
        #expect(CarbonFactors.kgPerLitre(grade: .premium, fuelType: .diesel) == CarbonFactors.petrolKgPerLitre)
        // No grade: whatever the car normally burns.
        #expect(CarbonFactors.kgPerLitre(grade: nil, fuelType: .diesel) == CarbonFactors.dieselKgPerLitre)
        #expect(CarbonFactors.kgPerLitre(grade: .other, fuelType: .flexFuel) == CarbonFactors.e85KgPerLitre)
        #expect(CarbonFactors.kgPerLitre(grade: nil, fuelType: .plugInHybrid) == CarbonFactors.petrolKgPerLitre)
        // Ten US gallons of petrol is the EPA's 88.87 kg.
        #expect(abs(CarbonFactors.kg(volume: 10, unit: .gallons, grade: .regular, fuelType: .gas) - 88.87) < 0.05)
        #expect(CarbonFactors.kg(volume: 10, unit: .kwh, grade: nil, fuelType: .electric) == 0)
    }

    @Test("Grid intensity defaults by region, world average otherwise, override wins")
    func gridIntensity() {
        #expect(GridIntensity.defaultGrams(forRegion: "US") == 390)
        #expect(GridIntensity.defaultGrams(forRegion: "fr") == 55)
        #expect(GridIntensity.defaultGrams(forRegion: "ZZ") == GridIntensity.worldAverageGrams)
        #expect(GridIntensity.defaultGrams(forRegion: nil) == GridIntensity.worldAverageGrams)

        let defaults = UserDefaults(suiteName: "CarbonEstimateTests")!
        defaults.removePersistentDomain(forName: "CarbonEstimateTests")
        #expect(!GridIntensity.isOverridden(defaults: defaults))
        #expect(GridIntensity.currentGrams(defaults: defaults) == GridIntensity.regionDefaultGrams)
        defaults.set(123, forKey: GridIntensity.overrideKey)
        #expect(GridIntensity.isOverridden(defaults: defaults))
        #expect(GridIntensity.currentGrams(defaults: defaults) == 123)
        defaults.removePersistentDomain(forName: "CarbonEstimateTests")
    }

    @Test("A plug-in splits fuel and electricity, and buckets by month")
    func plugInSplit() throws {
        let context = try TestStore.makeContext()
        let vehicle = Vehicle(name: "Volt", fuelType: .plugInHybrid, fuelUnit: .liters)
        context.insert(vehicle)
        // 20 L of petrol in November, 10 L in December, 100 kWh in December.
        _ = FillUp(date: TestStore.date(2026, 11, 20), odometer: 1_000, volume: 20, pricePerUnit: 1.5, unit: .liters, grade: .regular, vehicle: vehicle)
        _ = FillUp(date: TestStore.date(2026, 12, 5), odometer: 1_500, volume: 10, pricePerUnit: 1.5, unit: .liters, grade: .regular, vehicle: vehicle)
        _ = FillUp(date: TestStore.date(2026, 12, 9), odometer: 1_800, volume: 100, pricePerUnit: 0.2, unit: .kwh, vehicle: vehicle)

        let insights = CarbonInsights(fillUps: vehicle.fillUps ?? [], fuelType: .plugInHybrid, gridGramsPerKWh: 400, calendar: calendar)
        #expect(abs(insights.fuelKg - 30 * CarbonFactors.petrolKgPerLitre) < 0.001)
        #expect(abs(insights.electricKg - 40) < 0.001)
        #expect(insights.fuelLitres == 30)
        #expect(insights.kWh == 100)
        #expect(insights.entries == 3)
        #expect(insights.fuelShare.map { abs($0 - insights.fuelKg / insights.totalKg) < 0.0001 } == true)

        #expect(insights.months.count == 2)
        #expect(insights.months[0].month == calendar.date(from: DateComponents(year: 2026, month: 11, day: 1)))
        #expect(abs(insights.months[0].fuelKg - 20 * CarbonFactors.petrolKgPerLitre) < 0.001)
        #expect(insights.months[0].electricKg == 0)
        #expect(abs(insights.months[1].fuelKg - 10 * CarbonFactors.petrolKgPerLitre) < 0.001)
        #expect(abs(insights.months[1].electricKg - 40) < 0.001)

        // 800 units of distance in the window.
        let perDistance = try #require(insights.gramsPerDistance(distance: 800))
        #expect(abs(perDistance - insights.totalKg * 1000 / 800) < 0.001)
        #expect(insights.gramsPerDistance(distance: 0) == nil)
    }

    @Test("Per distance leaves out the first fill, whose fuel was burned before the window")
    func drivenFillsSkipFirst() throws {
        let context = try TestStore.makeContext()
        let vehicle = Vehicle(name: "Car", fuelUnit: .liters)
        context.insert(vehicle)
        vehicle.addFillUp(in: context, date: TestStore.date(2026, 12, 1), odometer: 1_000, volume: 40, price: 1.5)
        vehicle.addFillUp(in: context, date: TestStore.date(2026, 12, 8), odometer: 1_500, volume: 30, price: 1.5)
        let driven = CarbonInsights.drivenFills(vehicle.fillUps ?? [])
        #expect(driven.count == 1)
        #expect(driven.first?.odometer == 1_500)
        let insights = CarbonInsights(fillUps: driven, fuelType: .gas, gridGramsPerKWh: 400, calendar: calendar)
        let perDistance = try #require(insights.gramsPerDistance(distance: 500))
        #expect(abs(perDistance - 30 * CarbonFactors.petrolKgPerLitre * 1000 / 500) < 0.001)
    }

    @Test("A petrol-only car has no share to show, and an empty window is zero")
    func singleSourceAndEmpty() throws {
        let context = try TestStore.makeContext()
        let vehicle = Vehicle(name: "Car")
        context.insert(vehicle)
        vehicle.addFillUp(in: context, date: TestStore.date(2026, 12, 3), odometer: 1_000, volume: 10, price: 3)
        let insights = CarbonInsights(fillUps: vehicle.fillUps ?? [], fuelType: .gas, gridGramsPerKWh: 400, calendar: calendar)
        #expect(insights.fuelShare == nil)
        #expect(insights.electricKg == 0)
        #expect(abs(insights.fuelKg - 10 * CarbonFactors.litresPerUSGallon * CarbonFactors.petrolKgPerLitre) < 0.001)

        let empty = CarbonInsights(fillUps: [], fuelType: .gas, gridGramsPerKWh: 400, calendar: calendar)
        #expect(empty.totalKg == 0)
        #expect(empty.months.isEmpty)
        #expect(empty.gramsPerDistance(distance: 100) == nil)
    }
}
