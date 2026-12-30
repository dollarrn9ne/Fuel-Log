import Foundation
import FuelLogShared

/// Which reached milestones were shown, per vehicle, so each one is stamped
/// once. Only their names are kept, here and in the person's own iCloud
/// settings, so a stamp that landed on the iPhone isn't news on the iPad.
/// The milestones themselves are never stored.
@MainActor
enum MilestoneSeen {
    /// Stored keys: add, never rename.
    static func key(_ vehicle: Vehicle) -> String { "milestonesSeen.\(vehicle.id.uuidString)" }
    /// Set once the first Milestones page was opened.
    static let introducedKey = "milestonesIntroduced"

    static var iCloud: SettingsKeyValueStore { NSUbiquitousKeyValueStore.default }

    static func isIntroduced(defaults: UserDefaults = .standard, cloud: SettingsKeyValueStore? = nil) -> Bool {
        defaults.bool(forKey: introducedKey) || (cloud ?? iCloud).object(forKey: introducedKey) as? Bool == true
    }

    private static func seen(_ vehicle: Vehicle, _ defaults: UserDefaults, _ cloud: SettingsKeyValueStore) -> Set<String>? {
        let here = defaults.stringArray(forKey: key(vehicle)), elsewhere = cloud.object(forKey: key(vehicle)) as? [String]
        guard here != nil || elsewhere != nil else { return nil }
        return Set(here ?? []).union(elsewhere ?? [])
    }

    /// Reached milestones not shown yet, oldest first.
    static func new(_ all: [Milestone], for vehicle: Vehicle, defaults: UserDefaults = .standard, cloud: SettingsKeyValueStore? = nil) -> [Milestone] {
        let cloud = cloud ?? iCloud
        let reached = all.filter(\.isReached).sorted { ($0.reached?.date ?? .distantPast) < ($1.reached?.date ?? .distantPast) }
        guard let seen = seen(vehicle, defaults, cloud) else {
            // Never looked at this vehicle. With Milestones already
            // introduced, a car with history arrived from elsewhere (iCloud, a
            // backup, an import): that isn't news. A brand-new one starts empty.
            let logs = (vehicle.fillUps ?? []).count + (vehicle.services ?? []).count
            if isIntroduced(defaults: defaults, cloud: cloud), logs > 1 {
                markSeen(all, for: vehicle, defaults: defaults, cloud: cloud)
                return []
            }
            return reached
        }
        return reached.filter { !seen.contains($0.id) }
    }

    static func markSeen(_ all: [Milestone], for vehicle: Vehicle, defaults: UserDefaults = .standard, cloud: SettingsKeyValueStore? = nil) {
        let cloud = cloud ?? iCloud, key = key(vehicle)
        // Kept even when no longer reached: an edited log shouldn't bring the
        // same stamp back as news.
        let seen = (seen(vehicle, defaults, cloud) ?? []).union(all.filter(\.isReached).map(\.id)).sorted()
        if seen != defaults.stringArray(forKey: key) { defaults.set(seen, forKey: key) }
        if seen != cloud.object(forKey: key) as? [String] { cloud.set(seen, forKey: key) }
        if !defaults.bool(forKey: introducedKey) { defaults.set(true, forKey: introducedKey) }
        if cloud.object(forKey: introducedKey) as? Bool != true { cloud.set(true, forKey: introducedKey) }
    }
}
