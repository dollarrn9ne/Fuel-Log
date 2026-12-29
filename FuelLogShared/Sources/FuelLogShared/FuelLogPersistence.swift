import CoreData
import CloudKit
import Foundation

/// The Core Data stack that replaces `FuelLogContainer` (SwiftData) so the app
/// can use `NSPersistentCloudKitContainer` sharing. Not wired into the app yet;
/// see docs/family-sharing.md for the phased plan.
///
/// Two stores live in the App Group container, both mirrored to the same
/// CloudKit container:
/// - `default.store` – the private database. This is the exact file SwiftData
///   has been writing since 1.0, opened in place with no migration.
/// - `shared.store` – the shared database, holding vehicles other people have
///   shared with this user. Created on first launch of the sharing build.
public final class FuelLogPersistence {
    public enum Mode {
        /// Private + shared stores mirrored to CloudKit (the app).
        case cloud
        /// Private store on disk, no CloudKit (the App Clip, which only has the
        /// anonymous CloudKit entitlement and relays through the Worker).
        case localOnly
        /// Throwaway in-memory store (tests and previews).
        case inMemory
    }

    public static let appGroupIdentifier = "group.com.motosung.fuellog"

    /// Development builds on the Mac never sync. On 2026-12-19 a Mac debug run
    /// signed without a pinned CloudKit environment mirrored into the
    /// developer's real iCloud data and duplicated a vehicle. These builds now
    /// keep everything on the Mac, in their own store file, so nothing written
    /// while developing can be uploaded later by a build that does sync.
    /// App Store Mac builds are unaffected.
    public static var isMacDevelopmentBuild: Bool {
        #if DEBUG && targetEnvironment(macCatalyst)
        true
        #else
        false
        #endif
    }

    /// Development builds on a real iPhone, iPad or Apple Watch never sync
    /// either. That
    /// device usually carries the App Store version with the owner's data; a
    /// debug build over it would open the same file and mirror it into the
    /// Development iCloud, and the two could never be told apart again. It
    /// works on its own copy instead (see `copyRealStoreIfNeeded`). The
    /// simulator isn't affected.
    public static var isDeviceDevelopmentBuild: Bool {
        #if DEBUG && (os(iOS) || os(watchOS)) && !targetEnvironment(simulator) && !targetEnvironment(macCatalyst)
        true
        #else
        false
        #endif
    }

    /// Keeps everything on this device: no CloudKit store, no relay.
    public static var isLocalOnlyBuild: Bool { isMacDevelopmentBuild || isDeviceDevelopmentBuild }

    /// Gives a device development build the owner's data to look at, once, as
    /// a copy. The real store is only ever read.
    private static func copyRealStoreIfNeeded() {
        guard isDeviceDevelopmentBuild else { return }
        copyStore(named: "default", to: "device-development", in: applicationSupportURL)
    }

    /// Copies a SQLite store with its journal and its folder of large files.
    /// Does nothing when the copy exists or there is nothing to copy.
    public static func copyStore(named source: String, to copy: String, in folder: URL) {
        let files = FileManager.default
        let target = folder.appendingPathComponent("\(copy).store")
        guard !files.fileExists(atPath: target.path), files.fileExists(atPath: folder.appendingPathComponent("\(source).store").path) else { return }
        // The store itself last: until it is there the copy doesn't count,
        // so one cut short is made again.
        for suffix in ["-wal", "-shm"] {
            try? files.removeItem(at: folder.appendingPathComponent("\(copy).store\(suffix)"))
            try? files.copyItem(at: folder.appendingPathComponent("\(source).store\(suffix)"), to: folder.appendingPathComponent("\(copy).store\(suffix)"))
        }
        try? files.removeItem(at: folder.appendingPathComponent(".\(copy)_SUPPORT"))
        try? files.copyItem(at: folder.appendingPathComponent(".\(source)_SUPPORT"), to: folder.appendingPathComponent(".\(copy)_SUPPORT"))
        try? files.copyItem(at: folder.appendingPathComponent("\(source).store"), to: target)
    }

    /// Where SwiftData put the store: with one app group in the entitlements it
    /// chose that group's `Library/Application Support/default.store`.
    public static var privateStoreURL: URL {
        applicationSupportURL.appendingPathComponent(isMacDevelopmentBuild ? "mac-development.store" : isDeviceDevelopmentBuild ? "device-development.store" : "default.store")
    }

    public static var sharedStoreURL: URL {
        applicationSupportURL.appendingPathComponent("shared.store")
    }

    private static var applicationSupportURL: URL {
        let base = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier)
            ?? FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        let url = base.appendingPathComponent("Library/Application Support", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// A store failed to load. Says which, so the self-heal can tell the
    /// shared store (a local copy of other people's shared data, safe to
    /// re-download) from the user's own private store.
    public struct StoreLoadError: LocalizedError {
        public let failedStoreURLs: [URL]
        public let underlying: Error
        public var errorDescription: String? { underlying.localizedDescription }

        /// True when only the shared store failed and the private one loaded.
        public var onlySharedStoreFailed: Bool {
            !failedStoreURLs.isEmpty && failedStoreURLs.allSatisfy { $0.standardizedFileURL == FuelLogPersistence.sharedStoreURL.standardizedFileURL }
        }
    }

    public let container: NSPersistentCloudKitContainer
    public let mode: Mode
    public private(set) var privateStore: NSPersistentStore?
    public private(set) var sharedStore: NSPersistentStore?

    public var viewContext: NSManagedObjectContext { container.viewContext }

    /// Builds and loads the stack. Throws if any store fails to load; the
    /// caller decides whether to self-heal (see `FuelLogContainer` for the
    /// rules that have protected users' data so far).
    public init(mode: Mode, containerIdentifier: String = SharedLogging.cloudKitContainerIdentifier) throws {
        self.mode = mode
        container = NSPersistentCloudKitContainer(name: "FuelLog", managedObjectModel: FuelLogManagedObjectModel.shared)

        let privateDescription: NSPersistentStoreDescription
        switch mode {
        case .inMemory:
            privateDescription = NSPersistentStoreDescription(url: URL(fileURLWithPath: "/dev/null"))
        case .localOnly, .cloud:
            Self.copyRealStoreIfNeeded()
            privateDescription = NSPersistentStoreDescription(url: Self.privateStoreURL)
        }
        privateDescription.configuration = FuelLogManagedObjectModel.defaultConfigurationName
        privateDescription.setOption(true as NSNumber, forKey: NSPersistentHistoryTrackingKey)
        privateDescription.setOption(true as NSNumber, forKey: NSPersistentStoreRemoteChangeNotificationPostOptionKey)
        privateDescription.shouldMigrateStoreAutomatically = true
        privateDescription.shouldInferMappingModelAutomatically = true

        var descriptions = [privateDescription]

        if mode == .cloud {
            let privateOptions = NSPersistentCloudKitContainerOptions(containerIdentifier: containerIdentifier)
            privateOptions.databaseScope = .private
            privateDescription.cloudKitContainerOptions = privateOptions

            let sharedDescription = NSPersistentStoreDescription(url: Self.sharedStoreURL)
            sharedDescription.configuration = FuelLogManagedObjectModel.defaultConfigurationName
            sharedDescription.setOption(true as NSNumber, forKey: NSPersistentHistoryTrackingKey)
            sharedDescription.setOption(true as NSNumber, forKey: NSPersistentStoreRemoteChangeNotificationPostOptionKey)
            let sharedOptions = NSPersistentCloudKitContainerOptions(containerIdentifier: containerIdentifier)
            sharedOptions.databaseScope = .shared
            sharedDescription.cloudKitContainerOptions = sharedOptions
            descriptions.append(sharedDescription)
        }

        container.persistentStoreDescriptions = descriptions

        var loadError: Error?
        var failedURLs: [URL] = []
        container.loadPersistentStores { description, error in
            if let error {
                loadError = error
                if let url = description.url { failedURLs.append(url) }
            }
        }
        if let loadError { throw StoreLoadError(failedStoreURLs: failedURLs, underlying: loadError) }

        for store in container.persistentStoreCoordinator.persistentStores {
            if store.url == Self.sharedStoreURL { sharedStore = store } else { privateStore = store }
        }

        viewContext.automaticallyMergesChangesFromParent = true
        viewContext.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy
        viewContext.name = "FuelLog.viewContext"
    }

    /// Owner- or participant-side: the store an object lives in, so new related
    /// objects can be put in the same one (Core Data cannot relate objects in
    /// different stores).
    public func store(for object: NSManagedObject) -> NSPersistentStore? {
        object.objectID.persistentStore
    }
}
