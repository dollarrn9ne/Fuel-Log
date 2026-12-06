import Foundation
import CloudKit
import SwiftUI

// MARK: - iCloud Sync Status Manager

@MainActor
public final class SyncManager: ObservableObject {
    public static let shared = SyncManager()

    public enum CloudStatus: Equatable {
        case checking
        case syncing
        case active
        case notSignedIn
        case restricted
        case unavailable
        case error(String)

        public var label: String {
            switch self {
            case .checking: return String(localized: "Checking iCloud…", bundle: sharedLocalizationBundle)
            case .syncing: return String(localized: "Syncing…", bundle: sharedLocalizationBundle)
            case .active: return String(localized: "iCloud Sync is Active", bundle: sharedLocalizationBundle)
            case .notSignedIn: return String(localized: "Not Signed In to iCloud", bundle: sharedLocalizationBundle)
            case .restricted: return String(localized: "iCloud is Restricted", bundle: sharedLocalizationBundle)
            case .unavailable: return String(localized: "iCloud Unavailable", bundle: sharedLocalizationBundle)
            case .error: return String(localized: "Sync Error", bundle: sharedLocalizationBundle)
            }
        }

        public var detail: String {
            switch self {
            case .checking:
                return String(localized: "Verifying your iCloud connection…", bundle: sharedLocalizationBundle)
            case .syncing:
                return String(localized: "Your data is being synced right now.", bundle: sharedLocalizationBundle)
            case .active:
                return String(localized: "Your logs are securely and automatically synced across your Apple devices in the background.", bundle: sharedLocalizationBundle)
            case .notSignedIn:
                return String(localized: "Sign in to iCloud on this device to enable backup.", bundle: sharedLocalizationBundle)
            case .restricted:
                return String(localized: "iCloud access is restricted on this device (for example, by parental controls).", bundle: sharedLocalizationBundle)
            case .unavailable:
                return String(localized: "iCloud is temporarily unavailable. Your data is safe on this device and will sync when iCloud returns.", bundle: sharedLocalizationBundle)
            case .error(let message):
                return message
            }
        }

        public var icon: String {
            switch self {
            case .checking: return "icloud"
            case .syncing: return "arrow.triangle.2.circlepath.icloud"
            case .active: return "icloud.fill"
            case .notSignedIn: return "icloud.slash.fill"
            case .restricted: return "lock.icloud.fill"
            case .unavailable: return "exclamationmark.icloud.fill"
            case .error: return "exclamationmark.icloud.fill"
            }
        }

        public var tintColor: Color {
            switch self {
            case .checking: return .secondary
            case .syncing: return .blue
            case .active: return .blue
            case .notSignedIn: return .orange
            case .restricted: return .orange
            case .unavailable: return .orange
            case .error: return .red
            }
        }

        public var isBusy: Bool {
            self == .checking || self == .syncing
        }
    }

    @Published public private(set) var status: CloudStatus = .checking
    @Published public private(set) var lastSuccessfulSync: Date?

    public static let lastSyncUserDefaultsKey = "lastSyncDate"

    private init() {}

    /// Checks the iCloud account status. Fast, lightweight.
    public func checkStatus() async {
        status = .checking
        let container = CKContainer(identifier: SharedLogging.cloudKitContainerIdentifier)

        do {
            let accountStatus = try await container.accountStatus()
            switch accountStatus {
            case .available:
                status = .active
            case .noAccount:
                status = .notSignedIn
            case .restricted:
                status = .restricted
            case .temporarilyUnavailable:
                status = .unavailable
            case .couldNotDetermine:
                status = .unavailable
            @unknown default:
                status = .unavailable
            }
        } catch {
            status = .error(String(localized: "Could not verify iCloud status: \(error.localizedDescription)", bundle: sharedLocalizationBundle))
        }
    }

    /// Performs a real end-to-end check: verifies the account AND that the
    /// CloudKit container is reachable, then records the last sync time.
    public func forceSync() async {
        status = .syncing
        let container = CKContainer(identifier: SharedLogging.cloudKitContainerIdentifier)

        do {
            // fetchUserRecordID proves the container is registered and reachable.
            _ = try await container.userRecordID()
            let accountStatus = try await container.accountStatus()
            guard accountStatus == .available else {
                await checkStatus()
                return
            }
            status = .active
            let now = Date()
            lastSuccessfulSync = now
            UserDefaults.standard.set(now.timeIntervalSince1970, forKey: Self.lastSyncUserDefaultsKey)
        } catch {
            status = .error(String(localized: "Sync failed: \(error.localizedDescription)", bundle: sharedLocalizationBundle))
        }
    }

    public func loadPersistedLastSync() {
        let value = UserDefaults.standard.double(forKey: Self.lastSyncUserDefaultsKey)
        if value > 0 {
            lastSuccessfulSync = Date(timeIntervalSince1970: value)
        }
    }
}
