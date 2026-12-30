//
//  CarPlayChargingTests.swift
//  Fuel LogTests
//

import Testing
import Foundation
import CoreData
import CoreLocation
import FuelLogShared
@testable import Fuel_Log

@MainActor
struct CarPlayChargingTests {
    private func charger(_ name: String, fast: Int = 0, level2: Int = 0, milesAway: Double = 0) -> CarPlayStation {
        CarPlayStation(EVCharger(id: 1, name: name, lat: 37.4 + milesAway / 69, lon: -122, fast: fast, fastKW: 150, level2: level2, level2KW: 6.5))
    }

    private func electricCar(in context: NSManagedObjectContext) -> Vehicle {
        let car = Vehicle(name: "EV", fuelType: .electric, fuelUnit: .kwh, efficiencyUnit: .miPerKWh, tankCapacity: 75)
        context.insert(car)
        return car
    }

    @Test("The server's answer is read, plugs under the names drivers know")
    func decoding() throws {
        let json = #"{"chargers":[{"id":7,"name":"Mart","lat":37.7,"lon":-122.4,"address":"1355 Market St","network":null,"pricing":"$5 flat","open":false,"fast":1,"fastKW":50,"level2":12,"level2KW":7.7,"plugs":["J1772","J1772COMBO","TESLA","NEMA515"]}]}"#
        let found = try #require(try EVCharger.decode(Data(json.utf8)).first)
        #expect(found.plugNames == ["J1772", "CCS", "NACS"] && !found.open)
        #expect(found.capacityLines.count == 2)
        #expect(found.capacityLines[0].contains("1 × 50"))
        #expect(found.capacity(.dcFast, short: true)?.hasPrefix("1 × 50") == true)
        #expect(CarPlayStation(found).charger == found)
    }

    @Test("Only a rounded place is sent, and only where the database has chargers")
    func request() throws {
        let url = try #require(EVCharger.request(around: CLLocationCoordinate2D(latitude: 37.781234, longitude: -122.417890))?.url?.absoluteString)
        #expect(url == "https://chargers.inputfuellog.app/v1/nearby?lat=37.78&lon=-122.42")
        #expect(EVCharger.request(around: CLLocationCoordinate2D(latitude: 48.85, longitude: 2.35)) == nil)
    }

    @Test("Electric cars keep places for fast chargers, plug-in hybrids skip fast-only sites")
    func usable() throws {
        let context = try TestStore.makeContext()
        let car = electricCar(in: context)
        let slow = (0..<20).map { charger("S\($0)", level2: 2, milesAway: Double($0) * 0.1) }
        let fast = (0..<3).map { charger("F\($0)", fast: 4, milesAway: 5 + Double($0)) }
        let origin = CLLocation(latitude: 37.4, longitude: -122)
        let forEV = CarPlayStation.ranked(slow + fast, for: car, from: origin, charging: true)
        #expect(forEV.count == 12 && forEV.map(\.name).suffix(3) == ["F0", "F1", "F2"] && forEV.first?.name == "S0")
        car.fuelType = .plugInHybrid
        #expect(CarPlayStation.ranked(fast + [slow[0]], for: car, from: origin, charging: true).map(\.name) == ["S0"])
    }

    @Test("A place found by both searches is shown once")
    func unique() {
        let found = [charger("EVgo"), charger("EVgo", milesAway: 0.01), charger("EVgo", milesAway: 2), charger("Other")]
        #expect(CarPlayStation.unique(found).map(\.name) == ["EVgo", "EVgo", "Other"])
    }

    @Test("Fuel and charging at one place keep their own prices")
    func prices() throws {
        let context = try TestStore.makeContext()
        let car = Vehicle(name: "PHEV", fuelType: .plugInHybrid)
        context.insert(car)
        let place = GasLocation(name: "Corner", latitude: 37.4, longitude: -122)
        context.insert(place)
        context.insert(FillUp(date: TestStore.date(2026, 1, 1), volume: 8, pricePerUnit: 4.419, vehicle: car, location: place))
        context.insert(FillUp(date: TestStore.date(2026, 1, 2), volume: 9, pricePerUnit: 0.31, unit: .kwh, vehicle: car, location: place))
        let found = [CarPlayStation(name: "Corner", latitude: 37.4, longitude: -122)]
        #expect(CarPlayStation.ranked(found, for: car, from: nil).first?.lastPrice == 4.419)
        #expect(CarPlayStation.ranked(found, for: car, from: nil, charging: true).first?.lastPrice == 0.31)
        #expect(CarPlayStation.logged(for: car, charging: true).first?.lastPrice == 0.31)
    }

    @Test("A charge can be free, and is saved as the session it finishes")
    func save() throws {
        let context = try TestStore.makeContext()
        let car = electricCar(in: context)
        var draft = CarPlayChargeDraft()
        draft.choose(charger("Mart", fast: 4), for: car)
        #expect(draft.type == .dcFast && draft.sessionPowerKW == 150)
        let hybrid = Vehicle(name: "PHEV", fuelType: .plugInHybrid)
        context.insert(hybrid)
        var other = CarPlayChargeDraft()
        other.choose(charger("Mixed", fast: 4, level2: 2), for: hybrid)
        #expect(other.type == .publicLevel2 && other.sessionPowerKW == 6.5)
        let start = TestStore.date(2026, 1, 1)
        draft.session = ChargingSession(vehicleID: car.id, vehicleName: car.name, currencyRaw: "USD", chargerTypeRaw: ChargerType.dcFast.rawValue, startDate: start, endDate: start.addingTimeInterval(1_800), powerKW: 150)
        #expect(!draft.canSave && !draft.isAlreadyLogged(for: car))
        #expect(draft.energyPicker(for: car).options.contains(70), "an estimate never above what the battery holds")
        draft.kWh = 41.5; draft.pricePerKWh = 0
        let saved = try #require(try draft.insert(for: car, in: context))
        try context.save()
        #expect(saved.unit == .kwh && saved.volume == 41.5 && saved.chargerType == .dcFast && saved.durationMinutes == 30 && saved.date == start)
        #expect(saved.location?.name == "Mart" && draft.total == 0)
        #expect(draft.isAlreadyLogged(for: car), "so the car and the iPhone can't both log it")
    }

    @Test("Any amount and price can be picked")
    func pickers() throws {
        let context = try TestStore.makeContext()
        let car = electricCar(in: context)
        func pick(_ target: Double, _ start: CarPlayNumberPicker) -> Double? {
            var picker = start, result: Double?
            for _ in 0..<4 where result == nil {
                result = picker.options.last { $0 <= target + 1e-9 }.flatMap { picker.choose($0) }
            }
            return result
        }
        var draft = CarPlayChargeDraft()
        #expect(pick(41.5, draft.energyPicker(for: car)) == 41.5)
        #expect(pick(0.135, draft.pricePicker(for: car)) == 0.135, "a home rate has tenths of a cent")
        draft.type = .dcFast
        #expect(pick(0.48, draft.pricePicker(for: car)) == 0.48 && pick(0, draft.pricePicker(for: car)) == 0)
        draft.chooseNextType()
        #expect(draft.type == .home)
    }
}
