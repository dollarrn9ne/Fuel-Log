import CoreData
import Foundation
import CloudKit

/// Opens the app's persistence stack once per process, with the same
/// self-healing rules the SwiftData container had.
public enum FuelLogContainer {
    private static let wipeAttemptKey = "FuelLogContainer.didAttemptWipe"

    /// One stack per process. Two CloudKit-mirroring stacks on the same store
    /// file in one process is never right (and SwiftData trapped on it), so the
    /// app, its intents, the assistant and the Spotlight indexer all share this
    /// one. The widget and App Clip are separate processes and get their own.
    private static let cacheLock = NSLock()
    nonisolated(unsafe) private static var cached: FuelLogPersistence?

    /// `.cloud` for the app, `.localOnly` for the App Clip. The first caller's
    /// mode wins for the process.
    public static func makePersistence(mode: FuelLogPersistence.Mode = .cloud) -> Result<FuelLogPersistence, Error> {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        if let cached { return .success(cached) }
        // Mac development builds never mirror to iCloud (see
        // `FuelLogPersistence.isMacDevelopmentBuild`).
        let mode: FuelLogPersistence.Mode = (mode == .cloud && FuelLogPersistence.isMacDevelopmentBuild) ? .localOnly : mode
        let result = open(mode: mode)
        if case .success(let persistence) = result { cached = persistence }
        return result
    }

    /// The main-queue context of the process-wide stack.
    public static func viewContext() throws -> NSManagedObjectContext {
        try makePersistence().get().viewContext
    }

    private static func open(mode: FuelLogPersistence.Mode) -> Result<FuelLogPersistence, Error> {
        do {
            return .success(try FuelLogPersistence(mode: mode))
        } catch {
            print("🚨 Core Data failed to load. Error: \(error)")

            // Self-heal ONLY when it is safe to do so:
            // 1. Never wipe more than once per install, so a transient failure
            //    cannot trigger a destructive wipe on every launch.
            // 2. Only wipe if the user is signed into iCloud, so the data can be
            //    restored from the cloud. Otherwise keep the local store intact.
            guard mode == .cloud else { return .failure(error) }

            // Only the shared store (cars other people share with this user)
            // failed: it is a local copy of their iCloud data, so rebuild just
            // that file and leave the user's own store alone. This needs
            // neither the once-per-install flag nor an iCloud check, since
            // nothing of the user's own is at stake.
            if let loadError = error as? FuelLogPersistence.StoreLoadError, loadError.onlySharedStoreFailed {
                print("🔄 Only the shared store failed; rebuilding it and keeping the private store.")
                removeStoreFiles(at: FuelLogPersistence.sharedStoreURL)
                do {
                    return .success(try FuelLogPersistence(mode: mode))
                } catch {
                    print("❌ Shared store still failing. Error details: \(error)")
                    return .failure(error)
                }
            }

            guard !hasAttemptedWipe() else {
                print("⚠️ Self-heal skipped: a wipe was already attempted on this install.")
                return .failure(error)
            }

            guard isCloudKitAvailable() else {
                print("⚠️ Self-heal skipped: iCloud is unavailable, local data preserved.")
                return .failure(error)
            }

            markWipeAttempted()
            print("🔄 iCloud is healthy; wiping corrupted local database and retrying...")
            wipeLocalDatabases()

            do {
                print("🔄 Re-attempting store load after wipe...")
                return .success(try FuelLogPersistence(mode: mode))
            } catch {
                print("❌ FAILED AGAIN. Error details: \(error)")
                return .failure(error)
            }
        }
    }

    private static func hasAttemptedWipe() -> Bool {
        UserDefaults.standard.bool(forKey: wipeAttemptKey)
    }

    private static func markWipeAttempted() {
        UserDefaults.standard.set(true, forKey: wipeAttemptKey)
    }

    private static func isCloudKitAvailable() -> Bool {
        let semaphore = DispatchSemaphore(value: 0)
        var isAvailable = false

        CKContainer(identifier: SharedLogging.cloudKitContainerIdentifier).accountStatus { status, error in
            isAvailable = (status == .available && error == nil)
            semaphore.signal()
        }

        // Only reached on the rare failure path; cap the wait so we never hang startup.
        _ = semaphore.wait(timeout: .now() + 3)
        return isAvailable
    }

    private static func wipeLocalDatabases() {
        removeStoreFiles(at: FuelLogPersistence.privateStoreURL)
        removeStoreFiles(at: FuelLogPersistence.sharedStoreURL)
    }

    private static func removeStoreFiles(at url: URL) {
        try? FileManager.default.removeItem(at: url)
        try? FileManager.default.removeItem(at: URL(fileURLWithPath: url.path + "-wal"))
        try? FileManager.default.removeItem(at: URL(fileURLWithPath: url.path + "-shm"))
    }
}
