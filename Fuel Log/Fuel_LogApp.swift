//
//  Fuel_LogApp.swift
//  Fuel Log
//
//  Created by Denis Yeremuk on 3/12/26.
//

import CarPlay
import SwiftUI
import CoreData
import Combine
import CloudKit
@preconcurrency import UserNotifications
import FuelLogShared
import OSLog

private let sharedImportLog = Logger(subsystem: "com.motosung.fuellog", category: "SharedImport")

// MARK: - Quick Action Handling
@MainActor
class QuickActionManager: ObservableObject {
    static let shared = QuickActionManager()
    @Published var action: QuickAction? = nil
    /// Set when the request came from a menu command while the app is already
    /// running, so the handler can skip the cold-launch settling delay.
    @Published var actionIsImmediate = false

    /// Entry point for menu bar commands, as opposed to a Home Screen quick
    /// action or a URL, which both arrive during launch.
    func requestFromMenu(_ action: QuickAction) {
        actionIsImmediate = true
        self.action = action
    }

    enum QuickAction: String, Identifiable {
        case addFuel = "com.motosung.fuellog.addFuel"
        case addService = "com.motosung.fuellog.addService"
        case addVehicle = "com.motosung.fuellog.addVehicle"
        /// A charging session just ended: open Add Charge prefilled from it.
        case finishCharging = "com.motosung.fuellog.finishCharging"
        
        var id: String { rawValue }
    }
}

// MARK: - Menu Command Bus
//
// Menu bar commands are declared on the Scene, which can't reach the @State that
// drives the dashboard. This carries them down to whichever view owns the state:
// each command has exactly one handler, and that handler clears it.
//
// Separate from QuickActionManager because those cases are Home Screen shortcut
// identifiers with matching Info.plist entries; these are view actions.
@MainActor
final class MenuCommandBus: ObservableObject {
    static let shared = MenuCommandBus()
    private init() {}

    enum Command: Equatable {
        case showFuelLogs, showServiceLogs
        case toggleSatellite
        case showCharts, showTrips, showSettings
        case nextVehicle, previousVehicle
        /// Handled by opening Settings with `pendingSettingsAction` set.
        case exportBackup, exportCSV, importCSV, taxReport, serviceReport, showArchivedVehicles
    }

    /// The export and import flows are @State inside SettingsView, with their
    /// fileExporter and fileImporter attached there, so they only exist while
    /// Settings is on screen. Rather than duplicate that plumbing at the root
    /// just to reach it from a menu, the command opens Settings and leaves this
    /// for SettingsView to pick up as it appears.
    enum SettingsAction: Equatable {
        case exportBackup, exportCSV, importCSV, taxReport, serviceReport, showGarage
    }

    @Published var pending: Command?
    @Published var pendingSettingsAction: SettingsAction?

    /// The Settings-hosted action a command maps to, if any.
    static func settingsAction(for command: Command) -> SettingsAction? {
        switch command {
        case .exportBackup: return .exportBackup
        case .exportCSV: return .exportCSV
        case .importCSV: return .importCSV
        case .taxReport: return .taxReport
        case .serviceReport: return .serviceReport
        case .showArchivedVehicles: return .showGarage
        default: return nil
        }
    }

    func send(_ command: Command) { pending = command }

    /// Called by the view that owns the state for a command, so it doesn't fire
    /// twice if another observer re-renders.
    func consume(_ command: Command) {
        if pending == command { pending = nil }
    }
}

class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    /// Home Screen quick actions. Also re-run from Settings when the
    /// Service Logging switch changes, since the service item comes and goes
    /// with it (see ServiceLogging).
    static func installShortcutItems() {
        let fuelIcon = UIApplicationShortcutIcon(systemImageName: "fuelpump.fill")
        let serviceIcon = UIApplicationShortcutIcon(systemImageName: "wrench.and.screwdriver.fill")
        let vehicleIcon = UIApplicationShortcutIcon(systemImageName: "car.fill")

        var items = [UIApplicationShortcutItem(type: QuickActionManager.QuickAction.addFuel.rawValue, localizedTitle: String(localized: "Add New Fuel Log"), localizedSubtitle: nil, icon: fuelIcon, userInfo: nil)]
        if ServiceLogging.isEnabled {
            items.append(UIApplicationShortcutItem(type: QuickActionManager.QuickAction.addService.rawValue, localizedTitle: String(localized: "Add New Service Log"), localizedSubtitle: nil, icon: serviceIcon, userInfo: nil))
        }
        items.append(UIApplicationShortcutItem(type: QuickActionManager.QuickAction.addVehicle.rawValue, localizedTitle: String(localized: "Add New Vehicle"), localizedSubtitle: nil, icon: vehicleIcon, userInfo: nil))
        UIApplication.shared.shortcutItems = items
    }

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey : Any]? = nil) -> Bool {
        Self.installShortcutItems()
        // Collect MetricKit crash diagnostics for Report a Problem.
        CrashReportStore.shared.start()
        // Show our own notifications as banners while the app is open too
        // (shared-vehicle activity, charging done, maintenance due).
        UNUserNotificationCenter.current().delegate = self
        // Enable silent CloudKit pushes so shared fill-up submissions import in
        // the background (see SharedLoggingImporter).
        UIApplication.shared.registerForRemoteNotifications()
        return true
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    /// A tapped recap or milestone opens its page; everything else just opens
    /// the app, as before.
    ///
    /// Not the `async` form: that one reports back from a background thread,
    /// and UIKit, which takes the app's snapshot right then, crashes.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping @Sendable () -> Void) {
        let isTap = response.actionIdentifier == UNNotificationDefaultActionIdentifier
        let destination = isTap ? NotificationRoute.destination(from: response.notification.request.content.userInfo) : nil
        DispatchQueue.main.async {
            if let destination { NotificationRoute.shared.pending = destination }
            completionHandler()
        }
    }

    nonisolated func application(_ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any]) async -> UIBackgroundFetchResult {
        await SharedLoggingImporter.shared.importNow()
        return .newData
    }

    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        if let shortcutItem = options.shortcutItem {
            QuickActionManager.shared.action = QuickActionManager.QuickAction(rawValue: shortcutItem.type)
        }
        #if !targetEnvironment(macCatalyst)
        // Asked for every scene, the car's included; without this it would
        // get the phone's delegate instead of the one named in Info.plist.
        if connectingSceneSession.role == .carTemplateApplication {
            return UISceneConfiguration(name: "CarPlay", sessionRole: connectingSceneSession.role)
        }
        #endif
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }

    /// Portrait-locked on a regular iPhone, but an unfolded Duo reports a
    /// regular horizontal size class like an iPad, so it's freed to rotate.
    /// Reads the window's own traits rather than the device idiom, which
    /// stays `.phone` on Duo whether folded or not.
    ///
    /// Closed, Duo's own outer display is locked to `.portrait` regardless
    /// of its horizontal size class - requested directly ("turn off
    /// rotation for the outer screen"), after rotating it landscape left
    /// the whole dedicated outer-display layout (the icon column, the
    /// pill) badly squished, since that layout was only ever built for one
    /// fixed aspect. Detected the same way as everywhere else in this
    /// codebase that needs to single out Duo's outer display specifically
    /// (see MainDashboardView.trailingClusterWidth's own comment for the
    /// 70pt threshold and the 84pt on-device measurement it's based on) -
    /// checked ahead of, and regardless of, the horizontal-size-class
    /// branch below, since that alone wasn't actually preventing the
    /// rotation this is locking out.
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        guard let window else { return .portrait }
        if window.safeAreaInsets.right > 70 { return .portrait }
        return window.traitCollection.horizontalSizeClass == .regular ? .all : .portrait
    }
}

class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem, completionHandler: @escaping (Bool) -> Void) {
        QuickActionManager.shared.action = QuickActionManager.QuickAction(rawValue: shortcutItem.type)
        completionHandler(true)
    }

    // Family sharing: the user tapped a share link while the app was running.
    func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith cloudKitShareMetadata: CKShare.Metadata) {
        FamilySharing.shared.accept(cloudKitShareMetadata)
    }

    // ...or the link launched the app.
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        if let metadata = connectionOptions.cloudKitShareMetadata {
            FamilySharing.shared.accept(metadata)
        }
    }
}

// MARK: - Shared Logging Importer
//
// Owner side of the one-way relay: fetches FuelSubmission records that borrowers
// wrote to the public database for the owner's active share tokens, imports them
// as fill-ups, dedupes by clientSubmissionID, and cleans up. Also registers the
// silent-push subscriptions that trigger near-instant background imports.
@MainActor
@Observable
final class SharedLoggingImporter {
    static let shared = SharedLoggingImporter()

    /// Outcome of the most recent check for borrower submissions. Shown in
    /// Settings > Shared Vehicles so an owner can tell "nothing was sent"
    /// apart from "the check itself is failing" - the latter went unnoticed
    /// for months (a missing CloudKit index, 2026-09 to 2026-12) because
    /// `importNow` only logged its errors.
    enum CheckResult: Equatable {
        case nothingNew
        case imported(Int)
        /// New submissions were parked for the owner to accept or discard.
        case awaitingReview(Int)
        case failed(String)
    }

    /// A borrower's submission the owner hasn't accepted or discarded yet.
    /// Kept on this device (app group defaults) so the CloudKit record can be
    /// cleaned up either way once a decision is made.
    struct PendingSubmission: Codable, Identifiable, Equatable {
        let recordName: String
        let payload: FuelSubmissionPayload
        let receivedAt: Date
        var id: String { payload.clientSubmissionID }
    }

    /// Submissions waiting for the owner's decision, oldest first.
    private(set) var pending: [PendingSubmission] = []

    /// Whether borrower fill-ups wait for the owner to accept them (default)
    /// or go straight into the log. A mistyped odometer from a borrower can
    /// wreck the MPG figures, so the owner gets a look first.
    var reviewBeforeImport: Bool {
        didSet { UserDefaults.standard.set(reviewBeforeImport, forKey: Self.reviewKey) }
    }
    private static let reviewKey = "reviewBorrowerFillUps"
    private static let pendingKey = "pendingSubmissions"

    /// When the last check ran, or nil if none has yet. Persisted so the
    /// status survives relaunch.
    private(set) var lastCheck: Date?
    private(set) var lastResult: CheckResult?
    /// The most recent check that actually brought something in. Kept apart
    /// from `lastResult` because the 20-second poll overwrites that with
    /// "nothing new" almost immediately, which made a successful import look
    /// like it never happened (seen on the simulator).
    private(set) var lastImport: (date: Date, count: Int)?
    /// True while a check is in flight (drives the "Check Now" spinner).
    private(set) var isChecking = false

    private init() {
        let defaults = UserDefaults.standard
        reviewBeforeImport = defaults.object(forKey: Self.reviewKey) as? Bool ?? true
        if let data = UserDefaults(suiteName: FuelLogWidgetSnapshot.appGroupIdentifier)?.data(forKey: Self.pendingKey),
           let saved = try? JSONDecoder().decode([PendingSubmission].self, from: data) {
            pending = saved
        }
        if let date = defaults.object(forKey: Self.lastCheckKey) as? Date {
            lastCheck = date
            if let error = defaults.string(forKey: Self.lastErrorKey) {
                lastResult = .failed(error)
            } else {
                let count = defaults.integer(forKey: Self.lastImportedKey)
                lastResult = count > 0 ? .imported(count) : .nothingNew
            }
        }
        if !pending.isEmpty, lastResult == .nothingNew || lastResult == nil {
            lastResult = .awaitingReview(pending.count)
        }
        if let date = defaults.object(forKey: Self.lastImportDateKey) as? Date {
            lastImport = (date, max(1, defaults.integer(forKey: Self.lastImportCountKey)))
        }
    }

    private static let lastCheckKey = "sharedImportLastCheck"
    private static let undeletableKey = "sharedImportUndeletableRecords"
    private static let lastErrorKey = "sharedImportLastError"

    /// Public-database records we already imported but may not delete (the
    /// public database only lets a record's creator delete it, and borrower
    /// submissions are created by the borrower). Remembered so the cleanup
    /// isn't retried on every poll: before this, each such record cost a
    /// failing modify-records call every 20 seconds for as long as the app
    /// was open (seen 2026-12-09 on the simulator).
    private var undeletableRecordNames: Set<String> {
        get { Set(sharedDefaults?.stringArray(forKey: Self.undeletableKey) ?? []) }
        set { sharedDefaults?.set(Array(newValue), forKey: Self.undeletableKey) }
    }

    /// When the app last came to the foreground (or the user asked for a
    /// check). The poll runs every 20 s for a few minutes after that, when
    /// the owner is plausibly waiting for a borrower, then backs off; pushes
    /// and foreground transitions still import immediately.
    private var attentionStarted = Date()
    func noteUserAttention() { attentionStarted = Date() }
    var pollInterval: Duration {
        Date().timeIntervalSince(attentionStarted) < 180 ? .seconds(20) : .seconds(120)
    }
    private static let lastImportedKey = "sharedImportLastImported"
    private static let lastImportDateKey = "sharedImportLastImportDate"
    private static let lastImportCountKey = "sharedImportLastImportCount"

    private func record(_ result: CheckResult) {
        let now = Date()
        lastCheck = now
        lastResult = result
        let defaults = UserDefaults.standard
        defaults.set(now, forKey: Self.lastCheckKey)
        switch result {
        case .failed(let message):
            defaults.set(message, forKey: Self.lastErrorKey)
            defaults.set(0, forKey: Self.lastImportedKey)
        case .imported(let count):
            defaults.removeObject(forKey: Self.lastErrorKey)
            defaults.set(count, forKey: Self.lastImportedKey)
            lastImport = (now, count)
            defaults.set(now, forKey: Self.lastImportDateKey)
            defaults.set(count, forKey: Self.lastImportCountKey)
        case .nothingNew, .awaitingReview:
            defaults.removeObject(forKey: Self.lastErrorKey)
            defaults.set(0, forKey: Self.lastImportedKey)
        }
    }

    private func savePending() {
        let defaults = sharedDefaults
        if let data = try? JSONEncoder().encode(pending) {
            defaults?.set(data, forKey: Self.pendingKey)
        } else {
            defaults?.removeObject(forKey: Self.pendingKey)
        }
    }

    /// A short, user-readable reason for a failed CloudKit query. The raw
    /// description is appended so the exact code is still there for support.
    private static func describe(_ error: Error) -> String {
        guard let ck = error as? CKError else { return error.localizedDescription }
        let hint: String?
        switch ck.code {
        case .notAuthenticated: hint = String(localized: "Not signed in to iCloud")
        case .networkUnavailable, .networkFailure: hint = String(localized: "No internet connection")
        case .permissionFailure: hint = String(localized: "iCloud permission denied")
        case .serviceUnavailable, .requestRateLimited, .zoneBusy: hint = String(localized: "iCloud is temporarily unavailable")
        case .quotaExceeded: hint = String(localized: "iCloud storage is full")
        case .invalidArguments, .serverRejectedRequest: hint = String(localized: "The server rejected the request")
        default: hint = nil
        }
        if let hint { return String(localized: "\(hint) (\(ck.localizedDescription))") }
        return ck.localizedDescription
    }

    private var persistence: FuelLogPersistence?
    private let database = CKContainer(identifier: SharedLogging.cloudKitContainerIdentifier).publicCloudDatabase
    private let importedIDsKey = "importedSubmissionIDs"

    private var sharedDefaults: UserDefaults? {
        UserDefaults(suiteName: FuelLogWidgetSnapshot.appGroupIdentifier)
    }

    func configure(persistence: FuelLogPersistence) {
        self.persistence = persistence
    }

    // MARK: Push subscriptions (Phase 3)

    /// Subscribes to record creations for a token so the owner gets a silent
    /// push and imports in the background the moment a borrower submits.
    func registerSubscription(for token: UUID) {
        // Mac development builds stay off iCloud entirely (see
        // `FuelLogPersistence.isLocalOnlyBuild`).
        guard !FuelLogPersistence.isLocalOnlyBuild else { return }
        let db = database
        for address in Self.addresses(for: token) {
            let predicate = NSPredicate(format: "%K == %@", SharedLogging.Field.token, address)
            let subscription = CKQuerySubscription(
                recordType: SharedLogging.recordType,
                predicate: predicate,
                subscriptionID: "share-\(address)",
                options: [.firesOnRecordCreation]
            )
            let info = CKSubscription.NotificationInfo()
            info.shouldSendContentAvailable = true // silent background push
            subscription.notificationInfo = info
            Task { try? await db.save(subscription) }
        }
    }

    /// Where a link's submissions arrive: sealed ones under an address made
    /// from the token, those of links from before 2027.2.1 under the token.
    private static func addresses(for token: UUID) -> [String] {
        [SharedLoggingSeal.address(for: token).uuidString, token.uuidString]
    }

    func removeSubscription(for token: UUID) {
        // Mac development builds stay off iCloud entirely (see
        // `FuelLogPersistence.isLocalOnlyBuild`).
        guard !FuelLogPersistence.isLocalOnlyBuild else { return }
        let db = database
        for address in Self.addresses(for: token) {
            Task { try? await db.deleteSubscription(withID: "share-\(address)") }
        }
    }

    // MARK: Import

    /// Fetches and imports any pending submissions for the owner's active tokens.
    func importNow() async {
        // Mac development builds stay off iCloud entirely (see
        // `FuelLogPersistence.isLocalOnlyBuild`).
        guard !FuelLogPersistence.isLocalOnlyBuild else { return }
        guard let persistence else {
            sharedImportLog.error("importNow: persistence not configured")
            return
        }
        guard !isChecking else { return }
        isChecking = true
        defer { isChecking = false }
        let context = persistence.viewContext

        let activeTokens = ((try? context.fetch(ShareToken.self)) ?? []).filter { $0.isActive }
        sharedImportLog.log("importNow: \(activeTokens.count) active token(s)")
        guard !activeTokens.isEmpty else { return }

        // Query per token (CloudKit predicate `IN` support is limited).
        var fetched: [(CKRecord.ID, CKRecord, linkToken: UUID)] = []
        var firstFailure: String?
        // The tokens are kept out of the log: they open the submissions.
        for (linkToken, address) in activeTokens.map(\.token).flatMap({ token in Self.addresses(for: token).map { (token, $0) } }) {
            let predicate = NSPredicate(format: "%K == %@", SharedLogging.Field.token, address)
            let query = CKQuery(recordType: SharedLogging.recordType, predicate: predicate)
            do {
                let response = try await database.records(matching: query)
                sharedImportLog.log("importNow: \(response.matchResults.count) match(es)")
                for (recordID, result) in response.matchResults {
                    switch result {
                    case .success(let record):
                        fetched.append((recordID, record, linkToken))
                    case .failure(let error):
                        sharedImportLog.error("importNow: record fetch failed: \(error.localizedDescription, privacy: .public)")
                    }
                }
            } catch {
                sharedImportLog.error("importNow: query failed: \(error.localizedDescription, privacy: .public)")
                if firstFailure == nil { firstFailure = Self.describe(error) }
                continue
            }
        }
        // A failed query for any token is reported as a failed check even if
        // other tokens answered - the owner can't tell which borrower's
        // submissions are stuck, and a partial success would hide the problem.
        if let firstFailure {
            record(.failed(firstFailure))
            // Still import whatever the other tokens returned below.
        }
        guard !fetched.isEmpty else {
            sharedImportLog.log("importNow: no records fetched, exiting")
            if firstFailure == nil { record(.nothingNew) }
            return
        }

        let vehicles = (try? context.fetch(Vehicle.self)) ?? []
        var vehiclesByID: [UUID: Vehicle] = [:]
        for vehicle in vehicles { vehiclesByID[vehicle.id] = vehicle }
        // Existing stations, so a borrower's stop reuses the owner's pin for
        // the same forecourt instead of adding a duplicate (same rule as the
        // Log Fuel form).
        var stations = (try? context.fetch(GasLocation.self)) ?? []
        // Load the share zones now: at launch the map can still be empty, and
        // an empty map lets a shared car's fill-up pick a station from the
        // owner's private zone, which CloudKit refuses to mirror.
        FamilySharing.shared.refresh()

        var imported = Set(sharedDefaults?.stringArray(forKey: importedIDsKey) ?? [])
        let undeletable = undeletableRecordNames
        var recordsToDelete: [CKRecord.ID] = []
        var importedVehicleNames: [String] = []
        var queued: [(vehicle: String, by: String?)] = []
        var changedStore = false
        // Applied this run, so a failed save can undo exactly these.
        var appliedSubmissions: [(recordID: CKRecord.ID, submissionID: String)] = []

        for (recordID, record, linkToken) in fetched {
            guard let payload = FuelSubmissionPayload(record: record, linkToken: linkToken) else {
                sharedImportLog.error("importNow: record \(recordID.recordName, privacy: .public) failed to decode into a payload")
                continue
            }

            if imported.contains(payload.clientSubmissionID) {
                if !undeletable.contains(recordID.recordName) {
                    sharedImportLog.log("importNow: \(payload.clientSubmissionID, privacy: .public) already imported, cleaning up")
                    recordsToDelete.append(recordID) // already imported; just clean up
                }
                continue
            }
            if pending.contains(where: { $0.id == payload.clientSubmissionID }) {
                continue // still waiting on the owner; leave the record until they decide
            }
            guard let vehicle = vehiclesByID[payload.vehicleID] else {
                // Vehicle no longer exists locally; drop the submission.
                sharedImportLog.error("importNow: no local vehicle for id \(payload.vehicleID.uuidString, privacy: .public), dropping \(payload.clientSubmissionID, privacy: .public)")
                imported.insert(payload.clientSubmissionID)
                recordsToDelete.append(recordID)
                continue
            }

            if reviewBeforeImport {
                pending.append(PendingSubmission(recordName: recordID.recordName, payload: payload, receivedAt: Date()))
                queued.append((vehicle.name, payload.loggedBy))
            } else {
                apply(payload, to: vehicle, in: context, stations: &stations)
                changedStore = true
                imported.insert(payload.clientSubmissionID)
                recordsToDelete.append(recordID)
                importedVehicleNames.append(vehicle.name)
                appliedSubmissions.append((recordID, payload.clientSubmissionID))
            }
        }

        if changedStore {
            do {
                try context.save()
                WidgetSnapshotUpdater.update(from: context, lastSelectedVehicleID: UserDefaults.standard.string(forKey: "lastSelectedVehicleID") ?? "")
            } catch {
                // Nothing was stored: undo the inserts and leave these
                // submissions (and their CloudKit records) for the next check.
                sharedImportLog.error("importNow: save failed, rolling back \(appliedSubmissions.count) submission(s): \(error.localizedDescription, privacy: .public)")
                context.rollback()
                let failedIDs = Set(appliedSubmissions.map(\.submissionID))
                let failedRecords = Set(appliedSubmissions.map(\.recordID))
                imported.subtract(failedIDs)
                recordsToDelete.removeAll { failedRecords.contains($0) }
                importedVehicleNames.removeAll()
                if firstFailure == nil { firstFailure = Self.describe(error) }
                record(.failed(Self.describe(error)))
            }
        }
        if !importedVehicleNames.isEmpty || !recordsToDelete.isEmpty {
            sharedDefaults?.set(Array(imported), forKey: importedIDsKey)
        }
        if !queued.isEmpty {
            savePending()
            await postReviewNotification(queued: queued)
        }
        if !importedVehicleNames.isEmpty {
            await postImportNotification(vehicleNames: importedVehicleNames)
        }
        if firstFailure == nil {
            if !importedVehicleNames.isEmpty {
                record(.imported(importedVehicleNames.count))
            } else if !pending.isEmpty {
                record(.awaitingReview(pending.count))
            } else {
                record(.nothingNew)
            }
        }

        // Best-effort cleanup. The owner may lack delete permission on records a
        // borrower created (public DB creator-only), which is fine: the dedupe
        // set prevents any re-import.
        if !recordsToDelete.isEmpty {
            await cleanUp(recordsToDelete)
        }
    }

    /// Deletes imported submissions from the public database and remembers
    /// the ones CloudKit refuses, so they are never attempted again.
    private func cleanUp(_ recordIDs: [CKRecord.ID]) async {
        var refused: [String] = []
        do {
            let result = try await database.modifyRecords(saving: [], deleting: recordIDs)
            for (recordID, outcome) in result.deleteResults {
                if case .failure(let error) = outcome, Self.isPermanent(error) { refused.append(recordID.recordName) }
            }
        } catch {
            // Whole-operation failure: a permission error applies to all of them;
            // anything else (network) is retried next time.
            if Self.isPermanent(error) { refused = recordIDs.map(\.recordName) }
        }
        if !refused.isEmpty {
            sharedImportLog.log("importNow: \(refused.count) record(s) can't be deleted by this account; not retrying")
            undeletableRecordNames.formUnion(refused)
        }
    }

    /// Errors that won't change on retry: no permission, or the record is gone.
    private static func isPermanent(_ error: Error) -> Bool {
        guard let ck = error as? CKError else { return false }
        switch ck.code {
        case .permissionFailure, .unknownItem, .invalidArguments, .serverRejectedRequest: return true
        default: return false
        }
    }

    /// Turns a borrower's submission into a fill-up on the owner's vehicle:
    /// grade, station (reusing an existing pin for the same forecourt, the
    /// Log Fuel form's rule) and a "Logged by" line at the top of the notes.
    private func apply(_ payload: FuelSubmissionPayload, to vehicle: Vehicle, in context: NSManagedObjectContext, stations: inout [GasLocation]) {
        var location: GasLocation? = nil
        let station = payload.locationName.trimmingCharacters(in: .whitespacesAndNewlines)
        let lat = payload.hasCoordinates ? (payload.latitude ?? 0) : 0
        let lon = payload.hasCoordinates ? (payload.longitude ?? 0) : 0
        if !station.isEmpty || payload.hasCoordinates {
            let candidates = FamilySharing.shared.compatibleLocations(for: vehicle, from: stations)
            if let existing = GasLocation.matching(name: station, latitude: lat, longitude: lon, in: candidates) {
                location = existing
            } else {
                let loc = GasLocation(name: station, latitude: lat, longitude: lon)
                context.insert(loc, alongside: vehicle)
                stations.append(loc)
                location = loc
            }
        }

        var notes = payload.notes
        if let name = payload.loggedBy?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            notes = notes.isEmpty ? String(localized: "Logged by \(name)") : String(localized: "Logged by \(name)\n\(notes)")
        }

        let fill = FillUp(
            date: payload.date,
            odometer: vehicle.totalOdometer(payload.odometer, on: payload.date),
            volume: payload.volume,
            pricePerUnit: payload.pricePerUnit,
            isFullTank: payload.isFullTank,
            notes: notes,
            unit: FuelUnit(rawValue: payload.unitRaw) ?? .gallons,
            grade: payload.gradeRaw.flatMap { FuelGrade(rawValue: $0) },
            vehicle: vehicle,
            location: location
        )
        context.insert(fill, alongside: vehicle)
        if vehicle.fillUps == nil { vehicle.fillUps = [] }
        vehicle.fillUps?.append(fill)
    }

    // MARK: Review decisions

    /// Adds the waiting submission to its vehicle. Returns false if the
    /// vehicle has since been deleted (the submission is dropped either way).
    @discardableResult
    func accept(_ item: PendingSubmission) -> Bool {
        guard let persistence else { return false }
        let context = persistence.viewContext
        var applied = false
        if let vehicle = ((try? context.fetch(Vehicle.self)) ?? []).first(where: { $0.id == item.payload.vehicleID }) {
            var stations = (try? context.fetch(GasLocation.self)) ?? []
            FamilySharing.shared.refresh()
            apply(item.payload, to: vehicle, in: context, stations: &stations)
            do {
                try context.save()
            } catch {
                // Keep it waiting for review instead of losing it.
                sharedImportLog.error("accept: save failed, keeping \(item.id, privacy: .public) pending: \(error.localizedDescription, privacy: .public)")
                context.rollback()
                record(.failed(Self.describe(error)))
                return false
            }
            WidgetSnapshotUpdater.update(from: context, lastSelectedVehicleID: UserDefaults.standard.string(forKey: "lastSelectedVehicleID") ?? "")
            applied = true
        }
        finish(item)
        if applied { record(.imported(1)) }
        return applied
    }

    /// Throws the waiting submission away. It will not be offered again.
    func discard(_ item: PendingSubmission) {
        finish(item)
        if pending.isEmpty, lastResult != nil, case .awaitingReview = lastResult! { record(.nothingNew) }
    }

    func acceptAll() {
        for item in pending { accept(item) }
    }

    /// Marks the submission as handled so it is never re-imported, removes it
    /// from the queue, and deletes its CloudKit record (best effort).
    private func finish(_ item: PendingSubmission) {
        var imported = Set(sharedDefaults?.stringArray(forKey: importedIDsKey) ?? [])
        imported.insert(item.id)
        sharedDefaults?.set(Array(imported), forKey: importedIDsKey)
        pending.removeAll { $0.id == item.id }
        savePending()
        let db = database
        let recordID = CKRecord.ID(recordName: item.recordName)
        Task { _ = try? await db.modifyRecords(saving: [], deleting: [recordID]) }
    }

    private func postReviewNotification(queued: [(vehicle: String, by: String?)]) async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }

        let content = UNMutableNotificationContent()
        if queued.count == 1, let first = queued.first {
            content.title = String(localized: "Fill-Up to Review")
            if let name = first.by, !name.isEmpty {
                content.body = String(localized: "\(name) logged a fill-up for \(first.vehicle). Open Fuel Log to add it.")
            } else {
                content.body = String(localized: "A borrower logged a fill-up for \(first.vehicle). Open Fuel Log to add it.")
            }
        } else {
            content.title = String(localized: "Fill-Ups to Review")
            content.body = String(localized: "\(queued.count) borrower fill-ups are waiting in Fuel Log.")
        }
        content.sound = .default
        let request = UNNotificationRequest(identifier: "sharedReview-\(UUID().uuidString)", content: content, trigger: nil)
        try? await center.add(request)
    }

    private func postImportNotification(vehicleNames: [String]) async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }

        let content = UNMutableNotificationContent()
        let unique = Array(Set(vehicleNames))
        if unique.count == 1, let name = unique.first {
            content.title = String(localized: "New Fill-Up Logged")
            content.body = String(localized: "A shared fill-up was added to \(name).")
        } else {
            content.title = String(localized: "New Fill-Ups Logged")
            content.body = String(localized: "\(vehicleNames.count) shared fill-ups were imported.")
        }
        content.sound = .default
        let request = UNNotificationRequest(identifier: "sharedImport-\(UUID().uuidString)", content: content, trigger: nil)
        try? await center.add(request)
    }
}

// MARK: - App Entry Point
@main
struct Fuel_LogApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    /// See ServiceLogging - drops the service menu commands when off.
    @AppStorage(ServiceLogging.storageKey) private var serviceLoggingEnabled: Bool = true

    var persistenceResult: Result<FuelLogPersistence, Error> = FuelLogContainer.makePersistence()

    init() {
        // The widget / Live Activity charging buttons run their intents in
        // this process, possibly before any scene exists (background launch).
        ChargingSessionCoordinator.installWidgetBridge()
    }

    var body: some Scene {
        WindowGroup {
            switch persistenceResult {
            case .success(let persistence):
                ContentView()
                    .respectingReduceMotion()
                    .environment(\.managedObjectContext, persistence.viewContext)
                    .task {
                        SharedLoggingImporter.shared.configure(persistence: persistence)
                        SharedActivityNotifier.shared.start()
                        // Background/foreground transitions and push both trigger an
                        // import, but neither fires while the app is continuously in
                        // the foreground (e.g. the owner has Settings open the whole
                        // time a borrower submits). Poll as a fallback so a pending
                        // submission is never stuck waiting for a transition that may
                        // never come.
                        while !Task.isCancelled {
                            await SharedLoggingImporter.shared.importNow()
                            try? await Task.sleep(for: SharedLoggingImporter.shared.pollInterval)
                        }
                    }
                    #if targetEnvironment(macCatalyst)
                    .task {
                        // Smallest Mac window that still fits the floating
                        // card over a usable map; below it the card overlaps
                        // the map controls.
                        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
                            scene.sizeRestrictions?.minimumSize = CGSize(width: 720, height: 560)
                        }
                    }
                    #endif
                    .task {
                        // Keeps home charging rate plans in step with the user's
                        // other devices (iCloud key-value store).
                        await RatePlanStore.keepInSyncWithICloud()
                    }
                    .task {
                        // Personal preferences follow the person between devices
                        // through the same iCloud key-value store.
                        await SettingsSync.keepInSyncWithICloud(context: persistence.viewContext)
                    }
                    .onChange(of: scenePhase) { _, phase in
                        if phase == .active {
                            SharedLoggingImporter.shared.noteUserAttention()
                            Task { await SharedLoggingImporter.shared.importNow() }
                            RatePlanStore.pullFromCloud()
                            NSUbiquitousKeyValueStore.default.synchronize()
                        }
                    }
            case .failure(let error):
                // Show a graceful error state to the user rather than crashing
                VStack(spacing: 20) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 60))
                        .foregroundColor(.red)
                    Text("Database Error")
                        .font(.title)
                        .bold()
                    Text("The app could not load your saved data. This might be due to a schema mismatch or CloudKit error.")
                        .multilineTextAlignment(.center)
                        .foregroundColor(.secondary)
                        .padding(.horizontal)
                    
                    ScrollView {
                        Text(error.localizedDescription)
                            .font(.caption)
                            .foregroundColor(.red)
                            .padding()
                    }
                }
                .padding()
            }
        }
        // Menu bar commands, for the hardware-keyboard case on iPad. Routed
        // through QuickActionManager, the same bus the Home Screen quick actions
        // already use, so ContentView needs no changes to handle them.
        .commands {
            // On the Mac, ⌘N belongs to the File menu's first item. SwiftUI's
            // own "New Window" also claims it, and a duplicate shortcut crashes
            // the Mac menu bar at launch, so the Mac replaces that group.
            #if targetEnvironment(macCatalyst)
            CommandGroup(replacing: .newItem) { fileMenuItems }
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { MenuCommandBus.shared.send(.showSettings) }
                    .keyboardShortcut(",", modifiers: .command)
            }
            #else
            CommandGroup(after: .newItem) { fileMenuItems }
            #endif
            // Populates View, which the system otherwise renders as the rather
            // unfinished-looking "No Menu Items".
            CommandGroup(after: .toolbar) {
                Button("Fuel Logs") { MenuCommandBus.shared.send(.showFuelLogs) }
                    .keyboardShortcut("1", modifiers: .command)
                if serviceLoggingEnabled {
                    Button("Service Logs") { MenuCommandBus.shared.send(.showServiceLogs) }
                        .keyboardShortcut("2", modifiers: .command)
                }
                Divider()
                Button("Trends & Charts") { MenuCommandBus.shared.send(.showCharts) }
                    .keyboardShortcut("t", modifiers: .command)
                Button("Road Trips") { MenuCommandBus.shared.send(.showTrips) }
                    .keyboardShortcut("t", modifiers: [.command, .shift])
                Button("Archived Vehicles") { MenuCommandBus.shared.send(.showArchivedVehicles) }
                Divider()
                Button("Satellite Map") { MenuCommandBus.shared.send(.toggleSatellite) }
                    .keyboardShortcut("l", modifiers: .command)
                Divider()
                Button("Next Vehicle") { MenuCommandBus.shared.send(.nextVehicle) }
                    .keyboardShortcut("]", modifiers: .command)
                Button("Previous Vehicle") { MenuCommandBus.shared.send(.previousVehicle) }
                    .keyboardShortcut("[", modifiers: .command)
                #if !targetEnvironment(macCatalyst)
                Divider()
                Button("Settings…") { MenuCommandBus.shared.send(.showSettings) }
                #endif
            }
        }
    }

    /// File menu items, shared by the iPad (after the system's new-item
    /// group) and the Mac (in place of it).
    @ViewBuilder
    private var fileMenuItems: some View {
        Button("Log Fuel…") { QuickActionManager.shared.requestFromMenu(.addFuel) }
            .keyboardShortcut("n", modifiers: .command)
        if serviceLoggingEnabled {
            Button("Log Service…") { QuickActionManager.shared.requestFromMenu(.addService) }
                .keyboardShortcut("n", modifiers: [.command, .shift])
        }
        Divider()
        Button("New Vehicle…") { QuickActionManager.shared.requestFromMenu(.addVehicle) }
            .keyboardShortcut("n", modifiers: [.command, .option])
        Divider()
        Button("Export Backup…") { MenuCommandBus.shared.send(.exportBackup) }
            .keyboardShortcut("s", modifiers: .command)
        Button("Export Vehicle Data (CSV)…") { MenuCommandBus.shared.send(.exportCSV) }
        Button("Import Vehicle Data (CSV)…") { MenuCommandBus.shared.send(.importCSV) }
            .keyboardShortcut("o", modifiers: .command)
        Divider()
        Button("Tax Report…") { MenuCommandBus.shared.send(.taxReport) }
        if serviceLoggingEnabled {
            Button("Service Report…") { MenuCommandBus.shared.send(.serviceReport) }
        }
    }
}
