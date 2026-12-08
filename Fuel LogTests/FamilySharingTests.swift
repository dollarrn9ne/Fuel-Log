//
//  FamilySharingTests.swift
//  Fuel LogTests
//
//  The owner-side preparation for sharing a vehicle: stations and categories
//  shared with vehicles outside the share are cloned so no relationship ever
//  crosses a CloudKit zone. CloudKit itself is not involved here.
//

import Testing
import Foundation
import CoreData
import FuelLogShared
@testable import Fuel_Log

@MainActor
struct FamilySharingTests {
    @Test("A station used by another, unshared vehicle is cloned for the vehicle being shared")
    func clonesStationsSharedWithOutsiders() throws {
        let context = try TestStore.makeContext()
        let prius = Vehicle(name: "Prius")
        let truck = Vehicle(name: "Truck")
        context.insert(prius); context.insert(truck)
        let costco = GasLocation(name: "Costco", latitude: 38.7, longitude: -121.3)
        let onlyPrius = GasLocation(name: "Chevron Rocklin", latitude: 38.8, longitude: -121.2)
        context.insert(costco); context.insert(onlyPrius)
        let p1 = FillUp(volume: 8, pricePerUnit: 4, vehicle: prius, location: costco)
        let p2 = FillUp(volume: 7, pricePerUnit: 4, vehicle: prius, location: onlyPrius)
        let t1 = FillUp(volume: 20, pricePerUnit: 4, vehicle: truck, location: costco)
        let service = ServiceRecord(odometer: 100, type: .oilChange, cost: 50, vehicle: prius, location: costco)
        try context.save()

        let clones = FamilySharing.detachForeignReferences(of: prius, keeping: [], in: context)
        try context.save()

        #expect(clones == 1, "one clone covers both Prius records that used Costco")
        #expect(p1.location !== costco)
        #expect(p1.location?.name == "Costco")
        #expect(p1.location?.latitude == 38.7)
        #expect(service.location === p1.location, "both Prius records point at the same clone")
        #expect(p2.location === onlyPrius, "a station only the Prius uses is left alone")
        #expect(t1.location === costco, "the other vehicle keeps the original")
        #expect(try context.count(of: GasLocation.self) == 3)
    }

    @Test("Vehicles already in the share do not force a clone")
    func companionsShareStations() throws {
        let context = try TestStore.makeContext()
        let a = Vehicle(name: "A"); let b = Vehicle(name: "B")
        context.insert(a); context.insert(b)
        let station = GasLocation(name: "Shell", latitude: 0, longitude: 0)
        context.insert(station)
        _ = FillUp(volume: 1, pricePerUnit: 1, vehicle: a, location: station)
        _ = FillUp(volume: 1, pricePerUnit: 1, vehicle: b, location: station)
        try context.save()

        #expect(FamilySharing.detachForeignReferences(of: b, keeping: [a], in: context) == 0)
        #expect(try context.count(of: GasLocation.self) == 1)
    }

    @Test("Trip categories follow the same rule")
    func clonesCategories() throws {
        let context = try TestStore.makeContext()
        let a = Vehicle(name: "A"); let b = Vehicle(name: "B")
        context.insert(a); context.insert(b)
        let business = TripCategory(name: "Business")
        context.insert(business)
        let tripA = Trip(name: "Client visit", category: business, vehicle: a)
        let tripB = Trip(name: "Conference", category: business, vehicle: b)
        try context.save()

        #expect(FamilySharing.detachForeignReferences(of: a, keeping: [], in: context) == 1)
        #expect(tripA.category !== business)
        #expect(tripA.category?.name == "Business")
        #expect(tripB.category === business)
    }

    @Test("Without any shares every station is compatible with every vehicle")
    func compatibleLocationsWithoutShares() throws {
        let context = try TestStore.makeContext()
        let vehicle = Vehicle(name: "Solo")
        context.insert(vehicle)
        let stations = [GasLocation(name: "One", latitude: 0, longitude: 0), GasLocation(name: "Two", latitude: 0, longitude: 0)]
        stations.forEach { context.insert($0) }
        try context.save()
        // The shared instance has no shares on a test host; the zone map is empty for everything.
        #expect(FamilySharing.shared.compatibleLocations(for: vehicle, from: stations).count == 2)
    }
}
