//
//  RecapAndMilestoneAlertsTests.swift
//  Fuel LogTests
//

import Testing
import Foundation
import CoreData
import FuelLogShared
@testable import Fuel_Log

@MainActor
struct RecapAndMilestoneAlertsTests {
    private func at(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func car(_ context: NSManagedObjectContext, _ name: String, _ days: [Date]) -> Vehicle {
        let car = Vehicle(name: name)
        context.insert(car)
        for (index, day) in days.enumerated() { car.addFillUp(in: context, date: day, odometer: 1_000 + Double(index) * 300, volume: 10) }
        return car
    }

    @Test("The recap is about the month before the 1st, at 9, and only if something was logged")
    func month() throws {
        let context = try TestStore.makeContext()
        let quiet = car(context, "Quiet", [at(2026, 5, 3)]), busy = car(context, "Busy", [at(2026, 6, 3), at(2026, 6, 20)])
        let june = RecapAlerts.Plan(fireDate: at(2026, 7, 1, 9), destination: .monthlyReport(vehicle: busy.id, month: at(2026, 6, 1, 0)))
        #expect(RecapAlerts.plan(vehicles: [quiet, busy], selected: quiet.id, now: at(2026, 6, 21)) == june)
        #expect(RecapAlerts.plan(vehicles: [quiet, busy], now: at(2026, 7, 1, 8)) == june, "opening the app early on the 1st doesn't lose it")
        #expect(RecapAlerts.plan(vehicles: [quiet, busy], now: at(2026, 7, 1, 10)) == nil, "nothing in July yet")
        busy.isArchived = true
        #expect(RecapAlerts.plan(vehicles: [quiet, busy], now: at(2026, 6, 21)) == nil)
    }

    @Test("The selected car is the one it opens, if it was used")
    func selected() throws {
        let context = try TestStore.makeContext()
        let a = car(context, "A", [at(2026, 6, 3)]), b = car(context, "B", [at(2026, 6, 3), at(2026, 6, 4)])
        #expect(RecapAlerts.plan(vehicles: [a, b], selected: a.id, now: at(2026, 6, 21))?.destination.vehicle == a.id)
        #expect(RecapAlerts.plan(vehicles: [a, b], now: at(2026, 6, 21))?.destination.vehicle == b.id)
    }

    @Test("January 1 is the year, even after a quiet December")
    func year() throws {
        let context = try TestStore.makeContext()
        let car = car(context, "Car", [at(2026, 3, 3)])
        let plan = try #require(RecapAlerts.plan(vehicles: [car], now: at(2026, 12, 30)))
        #expect(plan.isYear && plan.fireDate == at(2027, 1, 1, 9))
        #expect(plan.destination == .yearInReview(vehicle: car.id, year: at(2026, 1, 1, 0)))
    }

    @Test("What a notification carries leads back to the same page")
    func route() {
        let id = UUID()
        for destination in [NotificationRoute.Destination.monthlyReport(vehicle: id, month: at(2026, 6, 1, 0)), .yearInReview(vehicle: id, year: at(2026, 1, 1, 0)), .milestones(vehicle: id)] {
            #expect(NotificationRoute.destination(from: NotificationRoute.userInfo(destination)) == destination)
        }
        #expect(NotificationRoute.destination(from: ["aps": 1]) == nil)
    }

    @Test("A milestone is announced once, never while the app is open, and never from old logs")
    func milestones() throws {
        let defaults = try #require(UserDefaults(suiteName: "alerts-test-\(UUID())"))
        let context = try TestStore.makeContext()
        let car = car(context, "Car", [at(2026, 6, 1)])
        let now = at(2026, 6, 21)
        func milestone(_ kind: Milestone.Kind, _ date: Date) -> Milestone { Milestone(kind: kind, value: 1, reached: .init(date: date)) }
        let fresh = milestone(.logged, at(2026, 6, 20)), old = milestone(.firstTrip, at(2025, 1, 1)), birthday = milestone(.birthday, now)
        #expect(MilestoneAlerts.takeDue([fresh, old, birthday], for: car, isWatching: false, now: now, defaults: defaults).map(\.kind) == [.logged])
        #expect(MilestoneAlerts.takeDue([fresh], for: car, isWatching: false, now: now, defaults: defaults).isEmpty)
        let seen = milestone(.stations, now)
        #expect(MilestoneAlerts.takeDue([seen], for: car, isWatching: true, now: now, defaults: defaults).isEmpty)
        #expect(MilestoneAlerts.takeDue([seen], for: car, isWatching: false, now: now, defaults: defaults).isEmpty, "it was on screen")
    }

    @Test("The next birthday, at 9, and the stamp is ready by then")
    func birthday() throws {
        let bought = at(2025, 7, 10, 18)
        let next = try #require(MilestoneAlerts.nextBirthday(bought: bought, now: at(2026, 6, 1)))
        #expect(next.years == 1 && next.date == at(2026, 7, 10, 9))
        #expect(MilestoneAlerts.nextBirthday(bought: bought, now: at(2026, 7, 10, 10))?.years == 5)
        let context = try TestStore.makeContext()
        let car = car(context, "Car", [])
        car.purchaseDate = bought
        #expect(Milestones.all(for: car, now: at(2026, 7, 10, 9)).first { $0.kind == .birthday }?.isReached == true)
    }

    @Test("Turning reminders off leaves the other notifications alone")
    func reminders() {
        #expect(SmartRemindersManager.isReminder("maint_1") && SmartRemindersManager.isReminder("doc_1_2_due") && SmartRemindersManager.isReminder("adblue_1"))
        #expect(![RecapAlerts.identifier, MilestoneAlerts.birthdayIdentifier(UUID()), "sharedActivity-1"].contains(where: SmartRemindersManager.isReminder))
    }
}
