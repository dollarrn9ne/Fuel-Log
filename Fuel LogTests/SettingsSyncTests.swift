//
//  SettingsSyncTests.swift
//  Fuel LogTests
//
//  The settings merge between this device and iCloud: a new device adopts the
//  person's settings, local changes publish without echoing back, device-only
//  keys never travel, and notification switches wait for permission.
//

import Testing
import Foundation
@testable import Fuel_Log

@MainActor
struct SettingsSyncTests {
    private func stores() -> (UserDefaults, UserDefaults) {
        let a = "SettingsSyncTests.local.\(UUID().uuidString)", b = "SettingsSyncTests.cloud.\(UUID().uuidString)"
        return (UserDefaults(suiteName: a)!, UserDefaults(suiteName: b)!)
    }
    private let prefix = SettingsSyncEngine.cloudPrefix

    @Test("A new device adopts iCloud's settings; keys only it has are published")
    func reconcile() {
        let (local, cloud) = stores()
        cloud.set("dark", forKey: prefix + "appTheme")
        cloud.set(false, forKey: prefix + "showsBudgetOnDashboard")
        local.set("light", forKey: "appTheme")
        local.set(450, forKey: "gridCarbonIntensityGrams")
        let engine = SettingsSyncEngine(local: local, cloud: cloud)
        let changed = engine.reconcile(notificationsAllowed: true)
        #expect(Set(changed) == ["appTheme", "showsBudgetOnDashboard"])
        #expect(local.string(forKey: "appTheme") == "dark")
        #expect(local.object(forKey: "showsBudgetOnDashboard") as? Bool == false)
        #expect(cloud.integer(forKey: prefix + "gridCarbonIntensityGrams") == 450)
    }

    @Test("Local changes publish once; values applied from iCloud don't echo back")
    func localChanges() {
        let (local, cloud) = stores()
        let engine = SettingsSyncEngine(local: local, cloud: cloud)
        engine.reconcile(notificationsAllowed: true)
        local.set("pins", forKey: "mapPinStyle")
        #expect(engine.localDidChange() == ["mapPinStyle"])
        #expect(cloud.string(forKey: prefix + "mapPinStyle") == "pins")
        #expect(engine.localDidChange().isEmpty)

        cloud.set("all", forKey: prefix + "mapPinScope")
        #expect(engine.cloudDidChange(notificationsAllowed: true) == ["mapPinScope"])
        #expect(local.string(forKey: "mapPinScope") == "all")
        #expect(engine.localDidChange().isEmpty)
    }

    @Test("Device-only keys never reach iCloud")
    func deviceOnlyKeys() {
        let (local, cloud) = stores()
        let engine = SettingsSyncEngine(local: local, cloud: cloud)
        engine.reconcile(notificationsAllowed: true)
        for key in ["appLockEnabled", "lastSelectedVehicleID", "hasSeenSplash", "lastSeenWhatsNewVersion", "lastSyncDate"] {
            local.set(true, forKey: key)
            #expect(SettingsSyncEngine.syncedKeys[key] == nil)
        }
        #expect(engine.localDidChange().isEmpty)
        #expect(cloud.dictionaryRepresentation().keys.allSatisfy { !$0.hasPrefix(prefix) })
    }

    @Test("A notification switch turned on elsewhere waits for permission; turning off always applies")
    func notificationSwitches() {
        let (local, cloud) = stores()
        let engine = SettingsSyncEngine(local: local, cloud: cloud)
        engine.reconcile(notificationsAllowed: false)
        cloud.set(true, forKey: prefix + "budgetAlertsEnabled")
        cloud.set(true, forKey: prefix + "liveActivityEnabled")
        #expect(engine.cloudDidChange(notificationsAllowed: false) == ["liveActivityEnabled"])
        #expect(local.bool(forKey: "budgetAlertsEnabled") == false)
        // The skipped switch isn't pushed back as off.
        #expect(engine.localDidChange() == [])
        #expect(cloud.bool(forKey: prefix + "budgetAlertsEnabled"))
        // Once allowed, it applies.
        #expect(engine.cloudDidChange(notificationsAllowed: true) == ["budgetAlertsEnabled"])

        local.set(true, forKey: "sharedLogAlertsEnabled")
        engine.localDidChange()
        cloud.set(false, forKey: prefix + "sharedLogAlertsEnabled")
        #expect(engine.cloudDidChange(notificationsAllowed: false) == ["sharedLogAlertsEnabled"])
    }

    @Test("Backup values round-trip through JSON with their types")
    func backupValues() throws {
        let values: [String: SyncedSettingValue] = ["appTheme": .string("dark"), "priceEntryInCents": .bool(true), "gridCarbonIntensityGrams": .int(380)]
        let decoded = try JSONDecoder().decode([String: SyncedSettingValue].self, from: JSONEncoder().encode(values))
        #expect(decoded == values)
    }
}
