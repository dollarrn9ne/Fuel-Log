//
//  SettingsSync.swift
//  Fuel Log
//
//  Personal preferences follow the person to their other devices through the
//  iCloud key-value store (the same store rate plans use), and ride along in
//  local backups. Device-specific state stays put: Face ID lock, the selected
//  vehicle, splash/What's New flags, caches and the app icon.
//

import Foundation
import CoreData
import UserNotifications
import FuelLogShared

/// One synced setting's value, in a form both stores and the backup JSON hold.
enum SyncedSettingValue: Codable, Equatable, Sendable {
    case bool(Bool)
    case int(Int)
    case string(String)

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let value = try? container.decode(Bool.self) { self = .bool(value) }
        else if let value = try? container.decode(Int.self) { self = .int(value) }
        else { self = .string(try container.decode(String.self)) }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .bool(let value): try container.encode(value)
        case .int(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        }
    }

    var propertyListValue: Any {
        switch self {
        case .bool(let value): value
        case .int(let value): value
        case .string(let value): value
        }
    }
}

/// The two stores the engine moves values between; UserDefaults and the
/// iCloud key-value store both already have this shape, and tests swap in a
/// second UserDefaults suite for iCloud.
protocol SettingsKeyValueStore: AnyObject {
    func object(forKey key: String) -> Any?
    func set(_ value: Any?, forKey key: String)
}

extension UserDefaults: SettingsKeyValueStore {}
extension NSUbiquitousKeyValueStore: SettingsKeyValueStore {}

/// The merge rules, kept free of notifications and iCloud so they can be
/// tested with fixed stores.
@MainActor
final class SettingsSyncEngine {
    enum Kind { case bool, int, string }

    /// Stored keys are a public contract: add, never rename.
    static let syncedKeys: [String: Kind] = [
        "appTheme": .string,
        "showsBudgetOnDashboard": .bool,
        BudgetAlerts.enabledKey: .bool,
        "smartRemindersEnabled": .bool,
        RecapAlerts.enabledKey: .bool,
        MilestoneAlerts.enabledKey: .bool,
        SharedActivityNotifier.enabledKey: .bool,
        "liveActivityEnabled": .bool,
        MapPinStyle.storageKey: .string,
        MapPinScope.storageKey: .string,
        "mapGroupsNearbyStops": .bool,
        DistanceStatMode.storageKey: .string,
        PriceEntry.centsKey: .bool,
        "entersTripMeter": .bool,
        Milestones.enabledKey: .bool,
        ServiceLogging.storageKey: .bool,
        GridIntensity.overrideKey: .int,
        FamilySharing.displayNameDefaultsKey: .string,
    ]

    /// Switches that post notifications. Another device turning one on only
    /// takes effect here once this device allows notifications; until then it
    /// stays off locally (and is retried at the next launch).
    static let notificationKeys: Set<String> = [
        "smartRemindersEnabled", BudgetAlerts.enabledKey, SharedActivityNotifier.enabledKey, RecapAlerts.enabledKey, MilestoneAlerts.enabledKey,
    ]

    /// Prefix in iCloud, so settings never collide with rate plans or purchases.
    static let cloudPrefix = "settings."

    let local: SettingsKeyValueStore
    let cloud: SettingsKeyValueStore
    /// Local values as last seen, so a local change can be told apart from one
    /// just applied from iCloud (which must not bounce back).
    private var lastKnown: [String: SyncedSettingValue] = [:]

    init(local: SettingsKeyValueStore, cloud: SettingsKeyValueStore) {
        self.local = local
        self.cloud = cloud
    }

    static func value(forKey key: String, in store: SettingsKeyValueStore, storeKey: String? = nil) -> SyncedSettingValue? {
        guard let kind = syncedKeys[key], let object = store.object(forKey: storeKey ?? key) else { return nil }
        switch kind {
        case .bool: return (object as? NSNumber).map { .bool($0.boolValue) }
        case .int: return (object as? NSNumber).map { .int($0.intValue) }
        case .string: return (object as? String).map { .string($0) }
        }
    }

    func localValue(_ key: String) -> SyncedSettingValue? { Self.value(forKey: key, in: local) }
    func cloudValue(_ key: String) -> SyncedSettingValue? { Self.value(forKey: key, in: cloud, storeKey: Self.cloudPrefix + key) }

    /// Every synced setting this device has set.
    func snapshot() -> [String: SyncedSettingValue] {
        Self.syncedKeys.keys.reduce(into: [:]) { result, key in result[key] = localValue(key) }
    }

    /// First run of a session: iCloud wins where it has a value (a new device
    /// adopts the person's settings); keys only this device has are published.
    /// Returns the keys whose local value changed.
    @discardableResult
    func reconcile(notificationsAllowed: Bool) -> [String] {
        var changed: [String] = []
        for key in Self.syncedKeys.keys.sorted() {
            if let remote = cloudValue(key) {
                if remote != localValue(key), apply(remote, forKey: key, notificationsAllowed: notificationsAllowed) {
                    changed.append(key)
                }
            } else if let mine = localValue(key) {
                cloud.set(mine.propertyListValue, forKey: Self.cloudPrefix + key)
            }
        }
        lastKnown = snapshot()
        return changed
    }

    /// Another device changed iCloud: take its values. Returns changed keys.
    @discardableResult
    func cloudDidChange(notificationsAllowed: Bool) -> [String] {
        var changed: [String] = []
        for key in Self.syncedKeys.keys.sorted() {
            guard let remote = cloudValue(key), remote != localValue(key) else { continue }
            if apply(remote, forKey: key, notificationsAllowed: notificationsAllowed) { changed.append(key) }
        }
        return changed
    }

    /// Something on this device wrote UserDefaults: publish synced keys that
    /// moved since last seen. Returns the keys pushed.
    @discardableResult
    func localDidChange() -> [String] {
        let current = snapshot()
        var pushed: [String] = []
        for key in Self.syncedKeys.keys.sorted() where current[key] != lastKnown[key] {
            cloud.set(current[key]?.propertyListValue, forKey: Self.cloudPrefix + key)
            pushed.append(key)
        }
        lastKnown = current
        return pushed
    }

    /// Writes a value locally (from iCloud or a backup). Skips a notification
    /// switch being turned on while notifications aren't allowed.
    @discardableResult
    func apply(_ value: SyncedSettingValue, forKey key: String, notificationsAllowed: Bool, updatesLastKnown: Bool = true) -> Bool {
        guard Self.syncedKeys[key] != nil else { return false }
        if Self.notificationKeys.contains(key), value == .bool(true), !notificationsAllowed { return false }
        local.set(value.propertyListValue, forKey: key)
        if updatesLastKnown { lastKnown[key] = value }
        return true
    }
}

/// App-side wiring: iCloud and UserDefaults observation, plus the side effects
/// a few settings need when they change without their Settings toggle.
@MainActor
enum SettingsSync {
    static let engine = SettingsSyncEngine(local: UserDefaults.standard, cloud: NSUbiquitousKeyValueStore.default)
    private static var context: NSManagedObjectContext?

    static func notificationsAllowed() async -> Bool {
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        return status == .authorized || status == .provisional || status == .ephemeral
    }

    /// Runs for the life of the app, e.g. from a `.task`.
    static func keepInSyncWithICloud(context: NSManagedObjectContext) async {
        self.context = context
        NSUbiquitousKeyValueStore.default.synchronize()
        applySideEffects(for: engine.reconcile(notificationsAllowed: await notificationsAllowed()))
        await withTaskGroup(of: Void.self) { group in
            group.addTask { @MainActor in
                for await _ in NotificationCenter.default.notifications(named: NSUbiquitousKeyValueStore.didChangeExternallyNotification) {
                    applySideEffects(for: engine.cloudDidChange(notificationsAllowed: await notificationsAllowed()))
                }
            }
            group.addTask { @MainActor in
                for await _ in NotificationCenter.default.notifications(named: UserDefaults.didChangeNotification) {
                    if !engine.localDidChange().isEmpty { NSUbiquitousKeyValueStore.default.synchronize() }
                }
            }
        }
    }

    /// Settings for a local backup.
    static func backupSnapshot() -> [String: SyncedSettingValue] { engine.snapshot() }

    /// Puts a backup's settings back. Written as local changes, so they also
    /// become the settings on the person's other devices.
    static func restore(_ settings: [String: SyncedSettingValue]) {
        Task { @MainActor in
            let allowed = await notificationsAllowed()
            var changed: [String] = []
            for (key, value) in settings.sorted(by: { $0.key < $1.key }) where engine.localValue(key) != value {
                if engine.apply(value, forKey: key, notificationsAllowed: allowed, updatesLastKnown: false) { changed.append(key) }
            }
            applySideEffects(for: changed)
        }
    }

    /// What the Settings toggles do in their onChange, for changes that arrive
    /// another way.
    private static func applySideEffects(for keys: [String]) {
        guard !keys.isEmpty else { return }
        let keys = Set(keys)
        let vehicles = (try? context?.fetch(Vehicle.self)) ?? []
        let remindersOn = UserDefaults.standard.bool(forKey: "smartRemindersEnabled")
        if keys.contains("smartRemindersEnabled") || keys.contains(ServiceLogging.storageKey) {
            if remindersOn {
                for vehicle in vehicles { SmartRemindersManager.shared.updateReminders(for: vehicle) }
            } else if keys.contains("smartRemindersEnabled") {
                SmartRemindersManager.shared.removeAllReminders()
            }
        }
        if keys.contains(RecapAlerts.enabledKey) { RecapAlerts.refresh(vehicles: vehicles) }
        if keys.contains(MilestoneAlerts.enabledKey) {
            if MilestoneAlerts.isEnabled { MilestoneAlerts.turnedOn(vehicles: vehicles) } else { MilestoneAlerts.turnedOff() }
        }
        if keys.contains(ServiceLogging.storageKey) {
            AppDelegate.installShortcutItems()
            if let context {
                WidgetSnapshotUpdater.update(from: context, lastSelectedVehicleID: UserDefaults.standard.string(forKey: "lastSelectedVehicleID") ?? "")
            }
        }
    }
}
