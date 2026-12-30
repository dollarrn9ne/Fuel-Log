import Foundation
import FuelLogShared

/// Which reached milestones this device has shown, per vehicle, so each one is
/// stamped once. The milestones themselves are never stored.
@MainActor
enum MilestoneSeen {
    static func key(_ vehicle: Vehicle) -> String { "milestonesSeen.\(vehicle.id.uuidString)" }
    /// Set once the first Milestones page was opened on this device.
    static let introducedKey = "milestonesIntroduced"

    /// Reached milestones not shown yet, oldest first.
    static func new(_ all: [Milestone], for vehicle: Vehicle, defaults: UserDefaults = .standard) -> [Milestone] {
        let reached = all.filter(\.isReached).sorted { ($0.reached?.date ?? .distantPast) < ($1.reached?.date ?? .distantPast) }
        guard let seen = defaults.stringArray(forKey: key(vehicle)) else {
            // Never looked at this vehicle here. With Milestones already
            // introduced, a car with history arrived from elsewhere (iCloud, a
            // backup, an import): that isn't news. A brand-new one starts empty.
            let logs = (vehicle.fillUps ?? []).count + (vehicle.services ?? []).count
            if defaults.bool(forKey: introducedKey), logs > 1 {
                markSeen(all, for: vehicle, defaults: defaults)
                return []
            }
            return reached
        }
        return reached.filter { !seen.contains($0.id) }
    }

    static func markSeen(_ all: [Milestone], for vehicle: Vehicle, defaults: UserDefaults = .standard) {
        let reached = all.filter(\.isReached).map(\.id)
        let old = defaults.stringArray(forKey: key(vehicle))
        // Kept even when no longer reached: an edited log shouldn't bring the
        // same stamp back as news.
        let seen = Set(old ?? []).union(reached).sorted()
        if seen != old { defaults.set(seen, forKey: key(vehicle)) }
        if !defaults.bool(forKey: introducedKey) { defaults.set(true, forKey: introducedKey) }
    }
}
