//
//  MilestonesTests.swift
//  Fuel LogTests
//

import Testing
import Foundation
import CoreData
import SwiftUI
import FuelLogShared
@testable import Fuel_Log

@MainActor
struct MilestonesTests {
    private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    private func car(_ context: NSManagedObjectContext, fuelType: FuelType = .gas, unit: FuelUnit = .gallons, odometer: OdometerUnit = .miles, efficiency: EfficiencyUnit = .mpgUS) -> Vehicle {
        let car = Vehicle(name: "Car", fuelType: fuelType, odometerUnit: odometer, fuelUnit: unit, efficiencyUnit: efficiency)
        context.insert(car)
        return car
    }

    private func find(_ kind: Milestone.Kind, _ car: Vehicle, now: Date? = nil) throws -> Milestone {
        try #require(Milestones.all(for: car, includesServices: true, now: now ?? day(2026, 12, 30)).first { $0.kind == kind })
    }

    @Test("A gas car gets 22, a plug-in all 24, on three pages, and each id once")
    func count() throws {
        let context = try TestStore.makeContext()
        let gas = Milestones.all(for: car(context), includesServices: true)
        let plugIn = Milestones.all(for: car(context, fuelType: .plugInHybrid), includesServices: true)
        #expect(gas.count == 22 && plugIn.count == 24)
        #expect(Milestones.pages(plugIn).map(\.count) == [8, 8, 8] && Milestones.pages(gas).count == 3)
        #expect(Set(plugIn.map(\.id)).count == 24)
        #expect(gas.allSatisfy { !$0.isReached && $0.fraction == 0 }, "an empty log has reached nothing")
        #expect(!Milestones.all(for: car(context), includesServices: false).contains { $0.kind == .onTime || $0.kind == .firstOilChange })
    }

    @Test("Distance is reached by the log that crossed it, and only from where the log starts")
    func distance() throws {
        let context = try TestStore.makeContext()
        let car = car(context)
        car.addFillUp(in: context, date: day(2026, 1, 1), odometer: 95_000, volume: 10)
        let crossing = car.addFillUp(in: context, date: day(2026, 3, 1), odometer: 100_004, volume: 10)
        car.addFillUp(in: context, date: day(2026, 6, 1), odometer: 105_200, volume: 10)
        let goals = Milestones.all(for: car, includesServices: true).filter { $0.kind == .odometer }
        #expect(goals.map(\.value).sorted() == [100_000, 200_000, 300_000], "50,000 was long past when the log began")
        let sixFigures = try #require(goals.first { $0.value == 100_000 })
        #expect(sixFigures.reached?.date == day(2026, 3, 1) && sixFigures.reached?.event?.id == crossing.id)
        #expect(goals.first { $0.value == 200_000 }?.remaining == 94_800)
        let logged = try find(.logged, car)
        #expect(logged.reached?.date == day(2026, 6, 1))
        #expect(abs(try find(.aroundTheEarth, car).current - 10_200) < 0.001)
    }

    @Test("Kilometres have their own Earth, Moon and coasts")
    func metric() throws {
        let context = try TestStore.makeContext()
        let car = car(context, unit: .liters, odometer: .kilometers, efficiency: .l100km)
        #expect(try find(.aroundTheEarth, car).goal == 40_075 && find(.toTheMoon, car).goal == 384_400 && find(.coastToCoast, car).goal == 3_000)
    }

    @Test("Best tank follows the unit's direction and ignores impossible ones", arguments: [EfficiencyUnit.mpgUS, .l100km])
    func bestTank(unit: EfficiencyUnit) throws {
        let context = try TestStore.makeContext()
        let car = car(context, efficiency: unit)
        car.addFillUp(in: context, date: day(2026, 1, 1), odometer: 0 + 1, volume: 10)
        var odometer = 1.0
        for (index, step) in [300.0, 310, 360, 290].enumerated() {
            odometer += step
            car.addFillUp(in: context, date: day(2026, 2 + index, 1), odometer: odometer, volume: 10)
        }
        #expect(try !find(.bestTank, car).isReached && find(.bestTank, car).current == 4)
        odometer += 305; car.addFillUp(in: context, date: day(2026, 6, 1), odometer: odometer, volume: 10)
        // A forgotten fill-up: 2,000 miles on ten gallons.
        odometer += 2_000; car.addFillUp(in: context, date: day(2026, 7, 1), odometer: odometer, volume: 10)
        #expect(try find(.bestTank, car).reached?.date == day(2026, 4, 1))
        #expect(try find(.longestTank, car).value == 360)
    }

    @Test("A top-up on the way isn't a long tank")
    func longestTank() throws {
        let context = try TestStore.makeContext()
        let car = car(context)
        var odometer = 100.0
        car.addFillUp(in: context, date: day(2026, 1, 1), odometer: odometer, volume: 10)
        for index in 0..<5 { odometer += 300 + Double(index); car.addFillUp(in: context, date: day(2026, 2, 1 + index), odometer: odometer, volume: 10) }
        car.addFillUp(in: context, date: day(2026, 3, 1), odometer: odometer + 250, volume: 8, full: false)
        car.addFillUp(in: context, date: day(2026, 3, 2), odometer: odometer + 500, volume: 9)
        #expect(try find(.longestTank, car).value == 304)
    }

    @Test("Stations count once each, however many records they have")
    func stations() throws {
        let context = try TestStore.makeContext()
        let car = car(context)
        for index in 0..<30 {
            // Two records a few metres apart for the same place, 26 places in all.
            let place = GasLocation(name: "Shell", latitude: 40 + Double(index % 26) * 0.1 + (index >= 26 ? 0.0003 : 0), longitude: -100)
            context.insert(place)
            car.addFillUp(in: context, date: day(2026, 1, 1).addingTimeInterval(Double(index) * 86_400), odometer: 1_000 + Double(index) * 100, volume: 10).location = place
        }
        #expect(try find(.manyStations, car).current == 26)
        #expect(try find(.stations, car).reached?.date == day(2026, 1, 25))
        #expect(try find(.regular, car).current == 2)
        // 2.5 degrees is nowhere near a coast to coast.
        #expect(try !find(.coastToCoast, car).isReached)
        let far = GasLocation(name: "Beach", latitude: 40, longitude: -60)
        context.insert(far)
        car.addFillUp(in: context, date: day(2026, 6, 1), odometer: 9_000, volume: 10).location = far
        #expect(try find(.coastToCoast, car).reached?.date == day(2026, 6, 1))
    }

    @Test("The regular names its station inside the app")
    func regular() throws {
        let context = try TestStore.makeContext()
        let car = car(context)
        let place = GasLocation(name: "Corner Station", latitude: 40, longitude: -100)
        context.insert(place)
        for index in 0..<26 { car.addFillUp(in: context, date: day(2026, 1, 1).addingTimeInterval(Double(index) * 86_400), odometer: 1_000 + Double(index), volume: 10).location = place }
        let regular = try find(.regular, car)
        #expect(regular.place == "Corner Station" && regular.reached?.date == day(2026, 1, 25))
    }

    @Test("Five services in a row on time; a late one starts over")
    func onTime() throws {
        let context = try TestStore.makeContext()
        let car = car(context)
        car.maintenanceInterval = 5_000; car.maintenanceIntervalMonths = 6
        func service(_ date: Date, _ odometer: Double) { context.insert(ServiceRecord(date: date, odometer: odometer, type: .oilChange, cost: 50, vehicle: car)) }
        service(day(2022, 1, 1), 1_000); service(day(2022, 7, 5), 6_200)
        #expect(try find(.onTime, car).current == 1, "a few days and miles over still counts")
        service(day(2023, 6, 1), 9_000)
        #expect(try find(.onTime, car).current == 0)
        for index in 0..<5 { service(day(2023, 9, 1).addingTimeInterval(Double(index) * 86_400 * 100), 12_000 + Double(index) * 3_000) }
        #expect(try find(.onTime, car).reached?.date == day(2023, 9, 1).addingTimeInterval(4 * 86_400 * 100))
        #expect(try find(.firstOilChange, car).reached?.date == day(2022, 1, 1))
    }

    @Test("A full year needs twelve months without a gap")
    func fullYear() throws {
        let context = try TestStore.makeContext()
        let car = car(context)
        for month in [1, 2, 3, 4, 5, 6, 7, 9, 10, 11, 12] { car.addFillUp(in: context, date: day(2025, month, 10), odometer: Double(month) * 100, volume: 10) }
        #expect(try find(.fullYear, car).current == 4, "August is missing")
        for month in 1...8 { car.addFillUp(in: context, date: day(2026, month, 10), odometer: 1_200 + Double(month) * 100, volume: 10) }
        #expect(try find(.fullYear, car).reached?.date == day(2026, 8, 10))
    }

    @Test("Six whole months under budget; the current month doesn't count yet")
    func onBudget() throws {
        let context = try TestStore.makeContext()
        let car = car(context)
        #expect(try find(.onBudget, car).needsSetup)
        car.monthlyBudget = 50
        for month in 1...6 { car.addFillUp(in: context, date: day(2026, month, 10), odometer: Double(month) * 100, volume: 10, price: 4) }
        #expect(try find(.onBudget, car, now: day(2026, 6, 20)).current == 5)
        #expect(try find(.onBudget, car, now: day(2026, 7, 1)).isReached)
        car.monthlyBudget = 30
        #expect(try !find(.onBudget, car, now: day(2026, 7, 1)).isReached)
    }

    @Test("Birthdays follow the purchase date, and each is its own milestone")
    func birthday() throws {
        let context = try TestStore.makeContext()
        let car = car(context)
        #expect(try find(.birthday, car).needsSetup)
        car.purchaseDate = day(2021, 3, 4)
        #expect(try find(.birthday, car, now: day(2021, 9, 5)).fraction == 0.5)
        #expect(try find(.birthday, car, now: day(2022, 3, 5)).id == "birthday.1")
        let five = try find(.birthday, car, now: day(2026, 12, 30))
        #expect(five.id == "birthday.5" && five.reached?.date == day(2026, 3, 4))
    }

    @Test("Charging milestones, and the surprises stay secret until they happen")
    func electricAndSurprises() throws {
        let context = try TestStore.makeContext()
        let car = car(context, fuelType: .electric, unit: .kwh, efficiency: .miPerKWh)
        #expect(try find(.luckyNumber, car).isSurprise && find(.onTheDot, car).isSurprise)
        car.addFillUp(in: context, date: day(2026, 1, 1), odometer: 77_700, volume: 600, price: 0.1).chargerTypeRaw = ChargerType.home.rawValue
        #expect(try !find(.firstChargeAway, car).isReached)
        car.addFillUp(in: context, date: day(2026, 2, 1), odometer: 77_777, volume: 500, price: 0.1).chargerTypeRaw = ChargerType.dcFast.rawValue
        #expect(try find(.firstChargeAway, car).isReached && find(.energy, car).isReached)
        #expect(try find(.luckyNumber, car).value == 77_777)
        #expect(try find(.onTheDot, car).value == 50)
        #expect(Milestones.isLucky(123_456) && !Milestones.isLucky(7_777) && !Milestones.isLucky(77_778))
        #expect(try find(.firstOilChange, car).isReached == false)
    }

    @Test("Each milestone is news once; a car that arrives with a history isn't")
    func seen() throws {
        let defaults = try #require(UserDefaults(suiteName: "milestones-test-\(UUID())"))
        let cloud = try #require(UserDefaults(suiteName: "milestones-cloud-\(UUID())"))
        let context = try TestStore.makeContext()
        let first = car(context), second = car(context)
        func all(_ car: Vehicle) -> [Milestone] { Milestones.all(for: car, includesServices: true, now: day(2026, 12, 30)) }
        for car in [first, second] {
            car.addFillUp(in: context, date: day(2026, 1, 1), odometer: 1_000, volume: 10)
            car.addFillUp(in: context, date: day(2026, 2, 1), odometer: 1_300, volume: 10)
        }
        #expect(MilestoneSeen.new(all(first), for: first, defaults: defaults, cloud: cloud).map(\.kind) == [.firstStamp], "waiting after the update")
        MilestoneSeen.markSeen(all(first), for: first, defaults: defaults, cloud: cloud)
        #expect(MilestoneSeen.new(all(first), for: first, defaults: defaults, cloud: cloud).isEmpty)
        #expect(MilestoneSeen.new(all(second), for: second, defaults: defaults, cloud: cloud).isEmpty, "already introduced, so its past isn't news")
        first.addFillUp(in: context, date: day(2026, 6, 1), odometer: 11_500, volume: 10)
        #expect(MilestoneSeen.new(all(first), for: first, defaults: defaults, cloud: cloud).map(\.kind) == [.logged])
        let new = car(context)
        new.addFillUp(in: context, date: day(2026, 7, 1), odometer: 10, volume: 10)
        #expect(MilestoneSeen.new(all(new), for: new, defaults: defaults, cloud: cloud).map(\.kind) == [.firstStamp], "a new car's first log is")
    
        // The other device: nothing local, but iCloud knows.
        let iPad = try #require(UserDefaults(suiteName: "milestones-ipad-\(UUID())"))
        MilestoneSeen.markSeen(all(first), for: first, defaults: defaults, cloud: cloud)
        #expect(MilestoneSeen.new(all(first), for: first, defaults: iPad, cloud: cloud).isEmpty)
        #expect(MilestoneSeen.isIntroduced(defaults: iPad, cloud: cloud))
    }

    @Test("Shared pictures render and the wording never names the place")
    func pictures() throws {
        let context = try TestStore.makeContext()
        let car = car(context)
        let place = GasLocation(name: "Secret Corner", latitude: 40, longitude: -100)
        context.insert(place)
        for index in 0..<30 { car.addFillUp(in: context, date: day(2025, 1, 1).addingTimeInterval(Double(index) * 86_400 * 20), odometer: 49_000 + Double(index) * 400, volume: 10).location = place }
        let all = Milestones.all(for: car, includesServices: true, now: day(2026, 12, 30))
        for milestone in all {
            let wording = MilestoneWording(milestone: milestone, vehicle: car)
            let words = [wording.title, wording.detail, wording.stamp.top, wording.stamp.middle, wording.stamp.bottom ?? ""]
            #expect(!words.contains { $0.contains("Secret Corner") } && !wording.title.isEmpty && !wording.detail.isEmpty)
        }
        #expect(all.first { $0.kind == .regular }?.place == "Secret Corner")
        let reached = all.filter(\.isReached)
        #expect(reached.count > 5)
        #expect(MilestonePicture.render(.all(reached, of: all.count), vehicle: car, locale: .current, layoutDirection: .leftToRight) != nil)
        #expect(MilestonePicture.render(.one(try #require(reached.first)), vehicle: car, locale: .current, layoutDirection: .leftToRight) != nil)
    }
}
