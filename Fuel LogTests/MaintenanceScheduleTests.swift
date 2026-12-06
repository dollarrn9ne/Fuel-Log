//
//  MaintenanceScheduleTests.swift
//  Fuel LogTests
//
//  Multiple maintenance schedules: the main interval from the vehicle's
//  fields, extras stored as JSON, each measured from its own last service.
//

import Testing
import Foundation
import SwiftData
import FuelLogShared
@testable import Fuel_Log

@MainActor
struct MaintenanceScheduleTests {
    private func daysAgo(_ days: Int) -> Date { Date().addingTimeInterval(-Double(days) * 86400) }

    @Test("A new vehicle measures from its first log and isn't due until the interval passes")
    func primaryFromLogStart() throws {
        let context = try TestStore.makeContext()
        let car = Vehicle(name: "Test")
        car.maintenanceInterval = 5000; car.maintenanceIntervalMonths = 6
        context.insert(car)
        car.addFillUp(in: context, date: daysAgo(40), odometer: 1000, volume: 10)
        car.addFillUp(in: context, date: daysAgo(20), odometer: 2500, volume: 10)
        #expect(car.isMaintenanceDue == false)
        let status = car.maintenanceStatus(for: car.primaryMaintenanceSchedule)
        #expect(status.remainingDistance == 3500)

        car.addFillUp(in: context, date: daysAgo(1), odometer: 6100, volume: 10)
        #expect(car.isMaintenanceDue)
        #expect(car.dueMaintenance.map(\.schedule.name) == ["Oil Change"])
    }

    @Test("An extra schedule resets on its own service type, not on oil changes")
    func extraScheduleResetsOnItsType() throws {
        let context = try TestStore.makeContext()
        let car = Vehicle(name: "Test")
        car.maintenanceInterval = 5000; car.maintenanceIntervalMonths = 12
        context.insert(car)
        let tyres = MaintenanceSchedule(name: "Tires", serviceType: .tires, distanceInterval: 10_000, monthInterval: nil)
        car.extraMaintenanceSchedules = [tyres]

        car.addFillUp(in: context, date: daysAgo(90), odometer: 1000, volume: 10)
        let oil = ServiceRecord(date: daysAgo(60), odometer: 4000, type: .oilChange, cost: 60, vehicle: car)
        let rotation = ServiceRecord(date: daysAgo(50), odometer: 5000, type: .tires, cost: 40, vehicle: car)
        context.insert(oil); context.insert(rotation)
        car.services = [oil, rotation]
        car.addFillUp(in: context, date: daysAgo(1), odometer: 12_000, volume: 10)

        let statuses = Dictionary(uniqueKeysWithValues: car.maintenanceStatuses.map { ($0.schedule.name, $0) })
        // Oil: 4000 + 5000 = 9000 < 12000 -> due.
        #expect(statuses["Oil Change"]?.isDue == true)
        // Tyres: 5000 + 10000 = 15000 -> 3000 left, not due.
        #expect(statuses["Tires"]?.isDue == false)
        #expect(statuses["Tires"]?.remainingDistance == 3000)
        #expect(car.dueMaintenance.map(\.schedule.name) == ["Oil Change"])
        #expect(car.soonestMaintenance?.schedule.name == "Oil Change")
    }

    @Test("Disabled schedules are ignored; the soonest picks the smallest share left")
    func soonestAndDisabled() throws {
        let context = try TestStore.makeContext()
        let car = Vehicle(name: "Test")
        car.maintenanceInterval = 10_000; car.maintenanceIntervalMonths = 0   // distance only
        context.insert(car)
        car.extraMaintenanceSchedules = [
            MaintenanceSchedule(name: "Brakes", serviceType: .brakes, distanceInterval: 4000, monthInterval: nil),
            MaintenanceSchedule(name: "Battery", serviceType: .battery, distanceInterval: 100, monthInterval: nil, isEnabled: false),
        ]
        car.addFillUp(in: context, date: daysAgo(30), odometer: 0, volume: 10)
        car.addFillUp(in: context, date: daysAgo(1), odometer: 3000, volume: 10)
        // Oil 70% left, brakes 25% left, battery would be due but is off.
        #expect(car.isMaintenanceDue == false)
        #expect(car.soonestMaintenance?.schedule.name == "Brakes")
        #expect(car.maintenanceStatuses.map(\.schedule.name) == ["Oil Change", "Brakes"])
    }

    @Test("Extra schedules round-trip through the JSON field")
    func jsonRoundTrip() throws {
        let car = Vehicle(name: "Test")
        #expect(car.maintenanceSchedulesJSON == nil)
        let schedules = [
            MaintenanceSchedule(name: "Tires", serviceType: .tires, distanceInterval: 30_000, monthInterval: 36),
            MaintenanceSchedule(name: "Annual Inspection", serviceType: .general, distanceInterval: nil, monthInterval: 12, isEnabled: false),
        ]
        car.extraMaintenanceSchedules = schedules
        #expect(car.maintenanceSchedulesJSON != nil)
        #expect(car.extraMaintenanceSchedules == schedules)
        car.extraMaintenanceSchedules = []
        #expect(car.maintenanceSchedulesJSON == nil)
    }

    @Test("Interval descriptions read naturally")
    func descriptions() {
        #expect(MaintenanceSchedule(name: "T", serviceType: .tires, distanceInterval: 30_000, monthInterval: 36).intervalDescription(odometerUnit: .miles) == "Every 30,000 miles or 36 months")
        #expect(MaintenanceSchedule(name: "T", serviceType: .tires, distanceInterval: nil, monthInterval: 1).intervalDescription(odometerUnit: .kilometers) == "Every 1 month")
        #expect(MaintenanceSchedule(name: "T", serviceType: .tires, distanceInterval: 5000, monthInterval: nil).intervalDescription(odometerUnit: .kilometers) == "Every 5,000 kilometers")
    }
}
