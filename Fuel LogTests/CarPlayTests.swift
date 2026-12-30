//
//  CarPlayTests.swift
//  Fuel LogTests
//
//  The CarPlay screens' logic. The templates themselves need a car, or an
//  iPhone connected to CarPlay Simulator.
//

import Testing
import Foundation
import CoreData
import CoreLocation
import FuelLogShared
@testable import Fuel_Log

@MainActor
struct CarPlayTests {
    private func gasCar(in context: NSManagedObjectContext) -> Vehicle {
        let car = Vehicle(name: "Car", tankCapacity: 14.5)
        context.insert(car)
        return car
    }

    @Test("A volume is picked in two taps, never from more than ten numbers")
    func volumePicker() {
        var picker = CarPlayNumberPicker(suggestion: 14.5, steps: [1, 0.1])
        #expect(picker.options == [10, 11, 12, 13, 14, 15, 16, 17, 18, 19])
        #expect(abs(picker.upperEnd(of: 12) - 12.9) < 1e-9)
        #expect(picker.choose(12) == nil)
        #expect(picker.options.count == 10 && !picker.canPageUp && !picker.canPageDown)
        #expect(picker.choose(picker.options[4]) == 12.4)
    }

    @Test("Paging moves by ten and stops at the bottom")
    func paging() {
        var picker = CarPlayNumberPicker(suggestion: 6, steps: [1, 0.1])
        #expect(picker.options.first == 2 && picker.canPageDown)
        picker.page(up: true)
        #expect(picker.options.first == 12)
        picker.page(up: false); picker.page(up: false)
        #expect(picker.options.first == 0 && !picker.canPageDown)
    }

    @Test("Any price can be reached, whatever the currency's smallest coin", arguments: [
        ("USD", FuelUnit.gallons, 4.19, 4.3), ("EUR", .liters, 1.799, 1.65), ("JPY", .liters, 172, 168), ("USD", .gallons, 0.07, 0.05),
    ])
    func prices(currency: String, unit: FuelUnit, target: Double, suggestion: Double) {
        var picker = CarPlayNumberPicker(suggestion: suggestion, steps: CarPlayFuelDraft.priceSteps(currencyCode: currency, unit: unit))
        var result: Double?
        for _ in 0..<4 where result == nil {
            let option = picker.options.last { $0 <= target + 1e-9 }
            result = option.flatMap { picker.choose($0) }
        }
        #expect(result == target)
    }

    @Test("A US gallon is priced to nine tenths of a cent, LPG and liters aren't")
    func nineTenths() throws {
        let context = try TestStore.makeContext()
        let car = gasCar(in: context)
        car.addFillUp(in: context, date: TestStore.date(2026, 1, 1), odometer: 1_000, volume: 10, price: 4.419)
        var picker = CarPlayFuelDraft().pricePicker(for: car)
        let dimes = picker.options[4]
        #expect(abs(picker.lowerEnd(of: dimes) - 4.409) < 1e-9 && abs(picker.upperEnd(of: dimes) - 4.499) < 1e-9)
        #expect(picker.choose(dimes) == nil)
        #expect(picker.choose(picker.options[1]) == 4.419)
        car.fuelType = .lpg
        #expect(CarPlayFuelDraft().pricePicker(for: car).ending == 0)
        car.fuelType = .gas; car.fuelUnit = .liters
        #expect(CarPlayFuelDraft().pricePicker(for: car).ending == 0)
    }

    @Test("The odometer can't be set below the last reading")
    func odometer() throws {
        let context = try TestStore.makeContext()
        let car = gasCar(in: context)
        car.addFillUp(in: context, date: TestStore.date(2026, 1, 1), odometer: 45_267, volume: 10)
        var picker = CarPlayFuelDraft().odometerPicker(for: car)
        #expect(picker.options.first == 45_200 && !picker.canPageDown)
        #expect(picker.choose(45_200) == nil)
        #expect(picker.options.first == 45_260)
        #expect(picker.choose(45_260) == nil)
        #expect(picker.options == [45_267, 45_268, 45_269])
        #expect(picker.choose(45_268) == 45_268)
    }

    @Test("Saving needs a volume and a price, and reuses a station already in the log")
    func save() throws {
        let context = try TestStore.makeContext()
        let car = gasCar(in: context)
        let costco = GasLocation(name: "Costco", latitude: 37.33, longitude: -122.03)
        context.insert(costco)
        var draft = CarPlayFuelDraft(station: CarPlayStation(name: "Costco", latitude: 37.3301, longitude: -122.0301))
        #expect(try draft.insert(for: car, in: context) == nil)
        draft.volume = 11.2; draft.pricePerUnit = 4.19; draft.isFullTank = false
        let fill = try #require(try draft.insert(for: car, in: context))
        try context.save()
        #expect(fill.volume == 11.2 && fill.unit == .gallons && !fill.isFullTank && fill.odometer == nil)
        #expect(fill.location === costco && fill.fuelGrade == .regular)
        #expect(try context.count(of: GasLocation.self) == 1)
        #expect(abs((draft.total ?? 0) - 46.928) < 0.001)
    }

    @Test("Stations come nearest first with what was paid there, twelve at most")
    func stations() throws {
        let context = try TestStore.makeContext()
        let car = gasCar(in: context)
        let shell = GasLocation(name: "Shell on Main", latitude: 37.4002, longitude: -122)
        context.insert(shell)
        car.addFillUp(in: context, date: TestStore.date(2026, 1, 1), odometer: 1_000, volume: 10, price: 4.05).location = shell
        car.addFillUp(in: context, date: TestStore.date(2026, 2, 1), odometer: 1_300, volume: 10, price: 4.25).location = shell
        let found = (0..<20).reversed().map { CarPlayStation(name: "S\($0)", latitude: 37.4 + Double($0) * 0.01, longitude: -122) }
        let ranked = CarPlayStation.ranked(found, for: car, from: CLLocation(latitude: 37.4, longitude: -122))
        #expect(ranked.count == 12 && ranked.map(\.name).prefix(3) == ["S0", "S1", "S2"])
        #expect(ranked[0].lastPrice == 4.25, "matched by place, though the names differ")
        #expect(ranked[1].lastPrice == nil)
        #expect(CarPlayStation.logged(for: car).map(\.name) == ["Shell on Main"])
        #expect(ranked[0].directionsURL?.absoluteString.contains("daddr=37.4,-122") == true)
    }

    @Test("A fill-up belongs to one of two stations on the same corner")
    func neighbors() throws {
        let context = try TestStore.makeContext()
        let car = gasCar(in: context)
        let arco = GasLocation(name: "ARCO", latitude: 37.4002, longitude: -122)
        context.insert(arco)
        car.addFillUp(in: context, date: TestStore.date(2026, 1, 1), odometer: 1_000, volume: 10, price: 4.419).location = arco
        // Sinclair is nearer to the logged spot, but the name decides.
        let found = [CarPlayStation(name: "Sinclair", latitude: 37.4001, longitude: -122), CarPlayStation(name: "ARCO", latitude: 37.4005, longitude: -122)]
        let ranked = CarPlayStation.ranked(found, for: car, from: nil)
        #expect(ranked.first { $0.name == "ARCO" }?.lastPrice == 4.419)
        #expect(ranked.first { $0.name == "Sinclair" }?.lastPrice == nil)
    }

    @Test("Prices keep the currency's digits", arguments: [
        ("USD", 4.1, "$4.10"), ("USD", 4.0, "$4.00"), ("USD", 4.419, "$4.419"), ("JPY", 172.0, "¥172"),
    ])
    func priceText(currency: String, value: Double, text: String) {
        #expect(CarPlayFuelDraft.priceText(value, currencyCode: currency, locale: Locale(identifier: "en_US")) == text)
    }

    @Test("Archived cars aren't offered; a full tank's or battery's range is")
    func garage() throws {
        let context = try TestStore.makeContext()
        let car = gasCar(in: context)
        let ev = Vehicle(name: "EV", fuelType: .electric, fuelUnit: .kwh, efficiencyUnit: .miPerKWh, tankCapacity: 75)
        context.insert(ev)
        let old = Vehicle(name: "Old")
        old.isArchived = true
        context.insert(old)
        #expect(CarPlayGarage.vehicles(in: context).map(\.name) == ["Car", "EV"])
        #expect(CarPlayGarage.fullTankRange(of: car) == nil)
        car.addFillUp(in: context, date: TestStore.date(2026, 1, 1), odometer: 1_000, volume: 10)
        car.addFillUp(in: context, date: TestStore.date(2026, 1, 8), odometer: 1_300, volume: 10)
        #expect(abs((CarPlayGarage.fullTankRange(of: car) ?? 0) - 435) < 0.01)
        for (day, odometer) in [(1, 1_000.0), (8, 1_200.0)] {
            context.insert(FillUp(date: TestStore.date(2026, 1, day), odometer: odometer, volume: 50, pricePerUnit: 0.2, unit: .kwh, vehicle: ev))
        }
        #expect(abs((CarPlayGarage.fullTankRange(of: ev) ?? 0) - 300) < 0.01, "4 mi/kWh on 75 kWh")
        ev.fuelType = .plugInHybrid
        #expect(CarPlayGarage.fullTankRange(of: ev) == nil)
    }

    @Test("Fuel logged without an odometer counts toward the next reading")
    func fuelWithoutOdometer() throws {
        let context = try TestStore.makeContext()
        let car = gasCar(in: context)
        car.addFillUp(in: context, date: TestStore.date(2026, 1, 1), odometer: 1_000, volume: 10)
        context.insert(FillUp(date: TestStore.date(2026, 1, 8), volume: 10, pricePerUnit: 4, vehicle: car))
        let last = car.addFillUp(in: context, date: TestStore.date(2026, 1, 15), odometer: 1_600, volume: 10)
        #expect(abs((car.averageEfficiency ?? 0) - 30) < 0.001, "600 miles on both tanks, not 60 MPG on one")
        #expect(abs((car.segmentEfficiencies()[last.id] ?? 0) - 30) < 0.001)
    }

    /// Xcode's generated scene manifest once replaced the one in Info.plist
    /// with an empty list, and nothing complained: the app just never opened
    /// in a car.
    @Test("The built app declares its CarPlay scene, with a class that exists")
    func sceneManifest() throws {
        let manifest = try #require(Bundle.main.object(forInfoDictionaryKey: "UIApplicationSceneManifest") as? [String: Any])
        let scenes = try #require(manifest["UISceneConfigurations"] as? [String: [[String: String]]])
        let carPlay = try #require(scenes["CPTemplateApplicationSceneSessionRoleApplication"]?.first)
        #expect(carPlay["UISceneConfigurationName"] == "CarPlay", "the name AppDelegate asks for")
        #expect(NSClassFromString(carPlay["UISceneDelegateClassName"] ?? "") != nil)
    }
}
