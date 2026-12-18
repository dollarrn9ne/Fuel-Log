//
//  SharedActivityNotifier.swift
//  Fuel Log
//
//  "Prius Prime 2.0: Den logged a fill-up." When CloudKit imports a log
//  that someone else wrote to a vehicle this user shares, post a local
//  notification. Reads Core Data's persistent history after the last token
//  it saw, keeps only CloudKit-import inserts of fill-ups and services, and
//  drops anything the current user authored on another of their devices.
//

import CoreData
import CloudKit
import UserNotifications
import FuelLogShared

@MainActor
final class SharedActivityNotifier {
    static let shared = SharedActivityNotifier()

    /// Settings › Shared Vehicles › New Log Alerts. On unless turned off.
    static let enabledKey = "sharedLogAlertsEnabled"
    static var isEnabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }

    private static let tokenKey = "sharedActivityHistoryToken"
    private nonisolated static let importAuthorPrefix = "NSCloudKitMirroringDelegate"
    /// How old a synced log may be and still count as new activity.
    private nonisolated static let recentWindow: TimeInterval = 2 * 24 * 60 * 60
    /// How far back a log's own date may be (a receipt logged a few days late still counts).
    private nonisolated static let recentLogDateWindow: TimeInterval = 7 * 24 * 60 * 60

    private var observer: NSObjectProtocol?
    private var pending: Task<Void, Never>?
    private var isRunning = false

    private init() {
        observer = NotificationCenter.default.addObserver(forName: .NSPersistentStoreRemoteChange, object: nil, queue: nil) { _ in
            Task { @MainActor in SharedActivityNotifier.shared.schedule() }
        }
    }

    /// Call once the store is up. The first run only records where history
    /// stands, so an existing user is not flooded with old logs.
    func start() { schedule() }

    private func schedule() {
        pending?.cancel()
        pending = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            await self?.run()
        }
    }

    private func run() async {
        guard !isRunning, let persistence = try? FuelLogContainer.makePersistence().get() else { return }
        isRunning = true
        defer { isRunning = false }
        let container = persistence.container
        let coordinator = container.persistentStoreCoordinator

        guard let since = Self.loadToken() else {
            if let now = coordinator.currentPersistentHistoryToken(fromStores: nil) { Self.saveToken(now) }
            return
        }

        let context = container.newBackgroundContext()
        let (inserted, latest): ([NSManagedObjectID], NSPersistentHistoryToken?) = await context.perform {
            let request = NSPersistentHistoryChangeRequest.fetchHistory(after: since)
            request.resultType = .transactionsAndChanges
            guard let result = try? context.execute(request) as? NSPersistentHistoryResult,
                  let transactions = result.result as? [NSPersistentHistoryTransaction] else { return ([], nil) }
            var ids: [NSManagedObjectID] = []
            for transaction in transactions where (transaction.author ?? "").hasPrefix(Self.importAuthorPrefix) {
                for change in transaction.changes ?? [] where change.changeType == .insert {
                    let entity = change.changedObjectID.entity.name
                    if entity == FuelLogManagedObjectModel.fillUpEntityName || entity == FuelLogManagedObjectModel.serviceRecordEntityName {
                        ids.append(change.changedObjectID)
                    }
                }
            }
            return (ids, transactions.last?.token)
        }
        if let latest { Self.saveToken(latest) }
        guard Self.isEnabled, !inserted.isEmpty else { return }

        // Group by vehicle, keeping only logs on shared vehicles that someone
        // other than the current user created.
        struct Batch { var vehicle: Vehicle; var fillUps = 0; var services = 0; var author: String? }
        var batches: [NSManagedObjectID: Batch] = [:]
        let sharing = FamilySharing.shared
        let viewContext = persistence.viewContext
        for id in inserted {
            guard let object = try? viewContext.existingObject(with: id) else { continue }
            let vehicle: Vehicle?
            let isFillUp: Bool
            let logDate: Date
            if let fillUp = object as? FillUp { vehicle = fillUp.vehicle; isFillUp = true; logDate = fillUp.date }
            else if let service = object as? ServiceRecord { vehicle = service.vehicle; isFillUp = false; logDate = service.date }
            else { continue }
            guard let vehicle, let share = sharing.share(for: vehicle) else { continue }
            guard let record = container.record(for: id),
                  let creator = record.creatorUserRecordID,
                  creator.recordName != CKCurrentUserDefaultName else { continue }
            // Only logs added recently, for a recent date. Accepting a share, a
            // new device or a reinstall imports the vehicle's whole history in
            // one go, and that is not "someone just logged a fill-up". The log's
            // own date matters too: sharing a car recreates its records in the
            // share's zone, so their creation dates are all new.
            let now = Date.now
            guard (record.creationDate ?? logDate) > now.addingTimeInterval(-Self.recentWindow),
                  logDate > now.addingTimeInterval(-Self.recentLogDateWindow) else { continue }
            var batch = batches[vehicle.objectID] ?? Batch(vehicle: vehicle)
            if isFillUp { batch.fillUps += 1 } else { batch.services += 1 }
            if batch.author == nil { batch.author = sharing.participantName(withUserRecordID: creator, in: share) }
            batches[vehicle.objectID] = batch
        }
        guard !batches.isEmpty, await Self.ensureAuthorized() else { return }

        let center = UNUserNotificationCenter.current()
        for batch in batches.values {
            let content = UNMutableNotificationContent()
            content.title = batch.vehicle.name
            content.body = Self.body(fillUps: batch.fillUps, services: batch.services, author: batch.author)
            content.sound = .default
            content.threadIdentifier = "sharedActivity-\(batch.vehicle.id.uuidString)"
            let request = UNNotificationRequest(identifier: "sharedActivity-\(UUID().uuidString)", content: content, trigger: nil)
            try? await center.add(request)
        }
    }

    static func body(fillUps: Int, services: Int, author: String?) -> String {
        let total = fillUps + services
        if let author {
            if fillUps == 1, services == 0 { return String(localized: "\(author) logged a fill-up.") }
            if services == 1, fillUps == 0 { return String(localized: "\(author) logged a service.") }
            return String(localized: "\(author) added \(total) logs.")
        }
        if fillUps == 1, services == 0 { return String(localized: "A fill-up was logged.") }
        if services == 1, fillUps == 0 { return String(localized: "A service was logged.") }
        return String(localized: "\(total) logs were added.")
    }

    /// Asks once if the person has never been asked; otherwise respects the
    /// existing answer.
    /// Shared with BudgetAlerts, which posts the same kind of one-off alert.
    static func ensureAuthorized() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral: return true
        case .notDetermined: return (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        default: return false
        }
    }

    // MARK: Token

    private static func loadToken() -> NSPersistentHistoryToken? {
        guard let data = UserDefaults.standard.data(forKey: tokenKey) else { return nil }
        return try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSPersistentHistoryToken.self, from: data)
    }

    private static func saveToken(_ token: NSPersistentHistoryToken) {
        guard let data = try? NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: true) else { return }
        UserDefaults.standard.set(data, forKey: tokenKey)
    }
}
