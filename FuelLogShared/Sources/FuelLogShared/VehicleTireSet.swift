import Foundation
import CoreData

/// Raw values are stored: add cases, never rename.
public enum TireKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case summer = "Summer"
    case winter = "Winter"
    case allSeason = "All-Season"
    case offRoad = "Off-Road"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .summer: return String(localized: "Summer Tires", bundle: sharedLocalizationBundle)
        case .winter: return String(localized: "Winter Tires", bundle: sharedLocalizationBundle)
        case .allSeason: return String(localized: "All-Season Tires", bundle: sharedLocalizationBundle)
        case .offRoad: return String(localized: "Off-Road Tires", bundle: sharedLocalizationBundle)
        }
    }

    public var icon: String {
        switch self {
        case .summer: return "sun.max.fill"
        case .winter: return "snowflake"
        case .allSeason: return "cloud.sun.fill"
        case .offRoad: return "mountain.2.fill"
        }
    }
}

/// One set of tires, and every stretch it was on the car, so it knows how far
/// it has gone.
public class VehicleTireSet: NSManagedObject {
    /// A stretch on the car. Odometer readings are true totals.
    public struct Mount: Codable, Equatable, Sendable {
        public var mountedOn: Date
        public var mountedAt: Double
        public var removedOn: Date?
        public var removedAt: Double?

        public init(mountedOn: Date, mountedAt: Double, removedOn: Date? = nil, removedAt: Double? = nil) {
            self.mountedOn = mountedOn; self.mountedAt = mountedAt
            self.removedOn = removedOn; self.removedAt = removedAt
        }
    }

    public var id: UUID {
        get { uuidValue(forKey: "id") }
        set { setValue(newValue, forKey: "id") }
    }
    /// Optional title ("Michelin CrossClimate"); empty shows the kind.
    public var name: String {
        get { stringValue(forKey: "name") }
        set { setValue(newValue, forKey: "name") }
    }
    public var kindRaw: String {
        get { stringValue(forKey: "kindRaw") }
        set { setValue(newValue, forKey: "kindRaw") }
    }
    /// "205/55 R16"
    public var size: String {
        get { stringValue(forKey: "size") }
        set { setValue(newValue, forKey: "size") }
    }
    public var notes: String {
        get { stringValue(forKey: "notes") }
        set { setValue(newValue, forKey: "notes") }
    }
    @NSManaged public var purchaseDate: Date?
    /// Driven before the set was tracked here.
    @NSManaged public var earlierDistance: Double
    public var mountsJSON: String {
        get { stringValue(forKey: "mountsJSON") }
        set { setValue(newValue, forKey: "mountsJSON") }
    }
    /// Worn out or sold: kept for its history, no longer offered.
    @NSManaged public var isRetired: Bool
    @NSManaged public var vehicle: Vehicle?

    public var kind: TireKind {
        get { TireKind(rawValue: kindRaw) ?? .summer }
        set { kindRaw = newValue.rawValue }
    }

    public var title: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? kind.displayName : trimmed
    }

    /// Oldest first.
    public var mounts: [Mount] {
        get { (try? JSONDecoder().decode([Mount].self, from: Data(mountsJSON.utf8))) ?? [] }
        set {
            let sorted = newValue.sorted { $0.mountedOn < $1.mountedOn }
            mountsJSON = (try? JSONEncoder().encode(sorted)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
        }
    }

    public var currentMount: Mount? { mounts.last { $0.removedOn == nil } }
    public var isMounted: Bool { currentMount != nil }

    /// Everything it has driven, the current stretch up to the last reading
    /// logged for the car.
    public var distance: Double {
        let now = vehicle?.lastOdometer
        return mounts.reduce(earlierDistance) { total, mount in
            guard let end = mount.removedAt ?? (mount.removedOn == nil ? now : nil) else { return total }
            return total + max(0, end - mount.mountedAt)
        }
    }

    public convenience init(id: UUID = UUID(), kind: TireKind, name: String = "", vehicle: Vehicle? = nil) {
        self.init(entity: FuelLogManagedObjectModel.entity(named: "VehicleTireSet"), insertInto: vehicle?.managedObjectContext)
        adoptRelated(vehicle)
        self.id = id
        self.kindRaw = kind.rawValue
        self.name = name
        self.vehicle = vehicle
    }
}

public extension Vehicle {
    var mountedTireSet: VehicleTireSet? { (tireSets ?? []).first(where: \.isMounted) }

    /// Puts `set` on the car, taking off whatever was there; nil only takes off.
    func swapTires(to set: VehicleTireSet?, on date: Date, odometer: Double) {
        for other in tireSets ?? [] where other.isMounted && other !== set {
            other.mounts = other.mounts.map { mount in
                guard mount.removedOn == nil else { return mount }
                var ended = mount
                ended.removedOn = date
                ended.removedAt = max(odometer, mount.mountedAt)
                return ended
            }
        }
        guard let set, !set.isMounted else { return }
        set.isRetired = false
        set.mounts = set.mounts + [VehicleTireSet.Mount(mountedOn: date, mountedAt: odometer)]
    }
}
