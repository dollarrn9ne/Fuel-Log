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
import MapKit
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

    // MARK: Following the car

    private static let bayArea = CLLocation(latitude: 37.45, longitude: -122.15)
    private static let citrusHeights = CLLocation(latitude: 38.68, longitude: -121.26)
    private func east(_ place: CLLocation, _ kilometers: Double) -> CLLocation {
        CLLocation(latitude: place.coordinate.latitude, longitude: place.coordinate.longitude + kilometers / (111.32 * cos(place.coordinate.latitude * .pi / 180)))
    }

    /// Reported from the road on 2026-12-30: gas stations 86 miles away. The
    /// visible map still showed the last city and said so after the search
    /// around the car had begun, which searched there again.
    @Test("A map left open in another city doesn't pull the search back there")
    func mapFromAnotherCity() {
        var follower = CarPlayMapFollower()
        let start = Date(timeIntervalSince1970: 1_000_000)
        #expect(follower.carMoved(to: Self.bayArea, isReading: false, now: start) == .search)
        follower.searching(around: Self.bayArea, now: start)
        follower.showed(now: start.addingTimeInterval(1))

        // Hours later the app comes back to the front, 86 miles on.
        let later = start.addingTimeInterval(3 * 3_600)
        follower.startFollowing(now: later)
        #expect(follower.carMoved(to: Self.citrusHeights, isReading: false, now: later.addingTimeInterval(1)) == .search)
        follower.searching(around: Self.citrusHeights, now: later.addingTimeInterval(1))
        let moved1 = follower.mapMoved(to: Self.bayArea, visibleMeters: 10_000, stationsInView: 0, car: Self.citrusHeights, now: later.addingTimeInterval(2))
        #expect(!moved1)
        follower.showed(now: later.addingTimeInterval(3))
        let moved2 = follower.mapMoved(to: Self.bayArea, visibleMeters: 10_000, stationsInView: 0, car: Self.citrusHeights, now: later.addingTimeInterval(4))
        #expect(!moved2)
        #expect(!follower.isBrowsing(now: later.addingTimeInterval(4)))
        #expect(follower.searchedAt === Self.citrusHeights)
    }

    @Test("Driving on refreshes, at most once a minute, and never while details are open")
    func driving() {
        var follower = CarPlayMapFollower()
        let start = Date(timeIntervalSince1970: 1_000_000), home = Self.citrusHeights
        follower.searching(around: home, now: start)
        #expect(follower.carMoved(to: east(home, 5), isReading: false, now: start.addingTimeInterval(30)) == .none, "too soon")
        #expect(follower.carMoved(to: east(home, 0.4), isReading: false, now: start.addingTimeInterval(90)) == .none)
        #expect(follower.carMoved(to: east(home, 1.5), isReading: false, now: start.addingTimeInterval(90)) == .reorder)
        follower.reordered(around: east(home, 1.5), now: start.addingTimeInterval(90))
        #expect(follower.carMoved(to: east(home, 2), isReading: false, now: start.addingTimeInterval(200)) == .none)
        #expect(follower.carMoved(to: east(home, 4), isReading: true, now: start.addingTimeInterval(200)) == .none)
        #expect(follower.carMoved(to: east(home, 4), isReading: false, now: start.addingTimeInterval(200)) == .search)
        follower.foundNothing()
        #expect(follower.carMoved(to: east(home, 4), isReading: false, now: start.addingTimeInterval(201)) == .search, "no coverage: tries again")
    }

    @Test("A map moved by the driver searches there and is left alone for a while")
    func browsing() {
        var follower = CarPlayMapFollower()
        let start = Date(timeIntervalSince1970: 1_000_000), home = Self.citrusHeights
        follower.searching(around: home, now: start)
        follower.showed(now: start)
        let moved3 = follower.mapMoved(to: east(home, 2), visibleMeters: 10_000, stationsInView: 0, car: home, now: start.addingTimeInterval(20))
        #expect(!moved3)
        let moved4 = follower.mapMoved(to: east(home, 40), visibleMeters: 10_000, stationsInView: 0, car: home, now: start.addingTimeInterval(20))
        #expect(moved4)
        follower.searching(around: east(home, 40), now: start.addingTimeInterval(20))
        #expect(follower.carMoved(to: east(home, 5), isReading: false, now: start.addingTimeInterval(120)) == .none, "the driver is looking elsewhere")
        // The map's own location button brings it back.
        let moved5 = follower.mapMoved(to: home, visibleMeters: 10_000, stationsInView: 0, car: home, now: start.addingTimeInterval(130))
        #expect(moved5)
        #expect(!follower.isBrowsing(now: start.addingTimeInterval(130)))
        // Zooming in where stations already show isn't a move.
        let moved7 = follower.mapMoved(to: east(home, 5), visibleMeters: 1_000, stationsInView: 4, car: home, now: start.addingTimeInterval(135))
        #expect(!moved7)
        // Or time does.
        let moved6 = follower.mapMoved(to: east(home, 80), visibleMeters: 10_000, stationsInView: 0, car: home, now: start.addingTimeInterval(140))
        #expect(moved6)
        #expect(follower.carMoved(to: home, isReading: false, now: start.addingTimeInterval(500)) == .search)
    }

    @Test("Without a search result, the nearest logged stations show, not the latest")
    func nearestLogged() throws {
        let context = try TestStore.makeContext()
        let car = gasCar(in: context)
        for index in 0..<20 {
            // The oldest ones are the ones close by.
            let spot = east(Self.citrusHeights, Double(index < 3 ? index : index * 20))
            let place = GasLocation(name: "S\(index)", latitude: spot.coordinate.latitude, longitude: spot.coordinate.longitude)
            context.insert(place)
            car.addFillUp(in: context, date: TestStore.date(2026, 1, 1 + index), odometer: Double(1_000 + index), volume: 10).location = place
        }
        #expect(CarPlayStation.logged(for: car, near: Self.citrusHeights).prefix(3).map(\.name) == ["S0", "S1", "S2"])
        #expect(CarPlayStation.logged(for: car).first?.name == "S19")
    }

    /// Seen in CarPlay Simulator on 2026-12-30: the map was moved to Folsom,
    /// and the stations that came were the ones nearest the car.
    @Test("With the map moved, the twelve shown are the ones there, with their distance from the car")
    func elsewhere() throws {
        let context = try TestStore.makeContext()
        let car = gasCar(in: context), home = Self.citrusHeights, folsom = east(home, 20)
        // One every kilometer, from the car to beyond Folsom.
        let found = (0..<30).map { index -> CarPlayStation in
            let spot = east(home, Double(index))
            return CarPlayStation(name: "S\(index)", latitude: spot.coordinate.latitude, longitude: spot.coordinate.longitude)
        }
        let shown = CarPlayStation.ranked(found, for: car, from: home, around: folsom)
        #expect(shown.count == 12 && shown.allSatisfy { ($0.distance ?? 0) > 13_000 })
        #expect(shown.map { $0.distance ?? 0 } == shown.map { $0.distance ?? 0 }.sorted())
        #expect(CarPlayStation.ranked(found, for: car, from: home).first?.name == "S0")
    }

    @Test("Where stations are rare the search reaches farther, around the same place")
    func widening() {
        let spot = CLLocationCoordinate2D(latitude: 38.8, longitude: -119.95)
        let small = MKCoordinateRegion(center: spot, span: MKCoordinateSpan(latitudeDelta: 0.07, longitudeDelta: 0.09))
        let areas = CarPlayStation.widening(small)
        #expect(areas.count == 3 && areas.allSatisfy { $0.center.latitude == spot.latitude && $0.center.longitude == spot.longitude })
        #expect(areas[0].span.latitudeDelta == 0.07 && abs(areas[1].span.latitudeDelta - 0.28) < 0.001 && areas[2].span.longitudeDelta <= 1.5)
        // A map zoomed out over a whole state is searched as it is, never smaller.
        let state = MKCoordinateRegion(center: spot, span: MKCoordinateSpan(latitudeDelta: 6, longitudeDelta: 9))
        #expect(CarPlayStation.widening(state).map(\.span.latitudeDelta) == [6])
    }
}
