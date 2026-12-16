//
//  VehicleDocumentTests.swift
//  Fuel LogTests
//
//  Vehicle documents (insurance, registration...): expiry status in whole
//  days, the cascade from the vehicle, backup round-trip and the reminder
//  dates the scheduler derives.
//

import Testing
import Foundation
import CoreData
import FuelLogShared
@testable import Fuel_Log

@MainActor
struct VehicleDocumentTests {
    private let calendar = Calendar(identifier: .gregorian)
    private func day(_ y: Int, _ m: Int, _ d: Int, hour: Int = 12) -> Date { TestStore.date(y, m, d, hour: hour) }
    private var laCalendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return c
    }

    @Test("Status counts whole calendar days and ignores the time of day")
    func statusInWholeDays() {
        let now = day(2026, 12, 16, hour: 23)
        let expiresToday = DocumentStatus(expiryDate: day(2026, 12, 16, hour: 1), reminderDays: 30, now: now, calendar: laCalendar)
        #expect(expiresToday.daysLeft == 0)
        #expect(expiresToday.level == .expiringSoon)

        let yesterday = DocumentStatus(expiryDate: day(2026, 12, 15), reminderDays: 30, now: now, calendar: laCalendar)
        #expect(yesterday.daysLeft == -1)
        #expect(yesterday.isExpired)

        let inWindow = DocumentStatus(expiryDate: day(2027, 1, 15), reminderDays: 30, now: now, calendar: laCalendar)
        #expect(inWindow.daysLeft == 30)
        #expect(inWindow.level == .expiringSoon)

        let fine = DocumentStatus(expiryDate: day(2027, 1, 16), reminderDays: 30, now: now, calendar: laCalendar)
        #expect(fine.daysLeft == 31)
        #expect(fine.level == .valid)
        #expect(fine.needsAttention == false)
    }

    @Test("A vehicle lists documents soonest first and flags only the ones needing attention")
    func vehicleDocumentOrderingAndAttention() throws {
        let context = try TestStore.makeContext()
        let car = Vehicle(name: "Test")
        context.insert(car)
        let now = day(2026, 12, 16)
        let insurance = VehicleDocument(kind: .insurance, expiryDate: day(2027, 6, 1), vehicle: car)
        let registration = VehicleDocument(kind: .registration, expiryDate: day(2026, 12, 30), reminderDays: 14, vehicle: car)
        let inspection = VehicleDocument(kind: .inspection, name: "MOT", expiryDate: day(2026, 12, 1), vehicle: car)
        context.insert(insurance); context.insert(registration); context.insert(inspection)
        try context.save()

        #expect(car.documents?.count == 3)
        #expect(car.documentsByExpiry.map(\.kind) == [.inspection, .registration, .insurance])
        #expect(car.documentsNeedingAttention(now: now, calendar: laCalendar).map(\.title) == ["MOT", "Registration"])
        #expect(inspection.title == "MOT")
        #expect(insurance.title == DocumentKind.insurance.displayName)
    }

    @Test("Deleting the vehicle removes its documents")
    func cascade() throws {
        let context = try TestStore.makeContext()
        let car = Vehicle(name: "Test")
        context.insert(car)
        context.insert(VehicleDocument(kind: .insurance, expiryDate: .now, vehicle: car))
        try context.save()
        #expect(try context.count(of: VehicleDocument.self) == 1)
        context.delete(car)
        try context.save()
        #expect(try context.count(of: VehicleDocument.self) == 0)
    }

    @Test("Documents survive a backup and restore, photo included")
    func backupRoundTrip() throws {
        let context = try TestStore.makeContext()
        let car = Vehicle(name: "Backup Car")
        context.insert(car)
        let photo = Data([0xFF, 0xD8, 0x01, 0x02])
        let id = UUID()
        context.insert(VehicleDocument(id: id, kind: .roadTax, name: "Vignette", expiryDate: day(2027, 3, 1), notes: "Sticker on the screen", reminderDays: 60, photoData: photo, vehicle: car))
        try context.save()

        let data = try FullBackup.exportData(context: context)
        try FullBackup.restore(from: data, context: context)

        let restored = try context.fetch(VehicleDocument.self)
        #expect(restored.count == 1)
        let doc = try #require(restored.first)
        #expect(doc.id == id)
        #expect(doc.kind == .roadTax)
        #expect(doc.name == "Vignette")
        #expect(doc.notes == "Sticker on the screen")
        #expect(doc.reminderDays == 60)
        #expect(doc.photoData == photo)
        #expect(abs(doc.expiryDate.timeIntervalSince(day(2027, 3, 1))) < 1)
        #expect(doc.vehicle?.name == "Backup Car")
    }

    @Test("Reminder dates: one at the start of the window and one on the day, both at 9 AM, none once passed")
    func reminderDates() {
        let now = day(2026, 12, 16, hour: 10)
        let expiry = day(2027, 1, 20)
        let dates = SmartRemindersManager.documentReminderDates(expiryDate: expiry, reminderDays: 30, now: now, calendar: laCalendar)
        #expect(dates.count == 2)
        let first = laCalendar.dateComponents([.year, .month, .day, .hour], from: dates[0])
        #expect(first.year == 2026 && first.month == 12 && first.day == 21 && first.hour == 9)
        let second = laCalendar.dateComponents([.year, .month, .day, .hour], from: dates[1])
        #expect(second.year == 2027 && second.month == 1 && second.day == 20 && second.hour == 9)

        // Already inside the window: only the expiry-day reminder is left.
        let soon = SmartRemindersManager.documentReminderDates(expiryDate: day(2026, 12, 20), reminderDays: 30, now: now, calendar: laCalendar)
        #expect(soon.count == 1)

        // Expires today, after 9 AM has passed: nothing to schedule.
        let today = SmartRemindersManager.documentReminderDates(expiryDate: day(2026, 12, 16), reminderDays: 30, now: now, calendar: laCalendar)
        #expect(today.isEmpty)

        // Expired: nothing.
        let gone = SmartRemindersManager.documentReminderDates(expiryDate: day(2026, 12, 1), reminderDays: 30, now: now, calendar: laCalendar)
        #expect(gone.isEmpty)
    }
}
