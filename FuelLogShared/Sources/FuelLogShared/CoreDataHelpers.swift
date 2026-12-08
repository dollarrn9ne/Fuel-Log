import CoreData
import Foundation

// MARK: - Property storage helpers for the model classes

extension NSManagedObject {
    /// Optional scalar attribute (`Int?`, `Double?`, `Bool?`). `@NSManaged`
    /// cannot express optional scalars, so these go through KVC, which keeps
    /// change tracking and observation intact.
    func optionalValue<T>(forKey key: String) -> T? {
        value(forKey: key) as? T
    }

    func setOptionalValue<T>(_ newValue: T?, forKey key: String) {
        setValue(newValue, forKey: key)
    }

    /// To-many relationship read as the unordered array SwiftData exposed.
    func toManyArray<T: NSManagedObject>(forKey key: String) -> [T]? {
        guard let set = value(forKey: key) as? Set<T> else { return [] }
        return Array(set)
    }

    func setToManyArray<T: NSManagedObject>(_ newValue: [T]?, forKey key: String) {
        setValue(newValue.map { NSSet(array: $0) } ?? NSSet(), forKey: key)
    }
}

// MARK: - Fetching in the shape the app used with SwiftData

public extension NSManagedObjectContext {
    /// `try modelContext.fetch(Vehicle.self, predicate: …, sortBy: …)`.
    func fetch<T: NSManagedObject>(_ type: T.Type, predicate: NSPredicate? = nil, sortBy: [NSSortDescriptor] = [], limit: Int = 0) throws -> [T] {
        let request = NSFetchRequest<T>(entityName: String(describing: type))
        request.predicate = predicate
        request.sortDescriptors = sortBy.isEmpty ? nil : sortBy
        request.fetchLimit = limit
        return try fetch(request)
    }

    /// `try modelContext.count(of: FillUp.self)`.
    func count<T: NSManagedObject>(of type: T.Type, predicate: NSPredicate? = nil) throws -> Int {
        let request = NSFetchRequest<T>(entityName: String(describing: type))
        request.predicate = predicate
        return try count(for: request)
    }

    /// Inserts `object` into this context and into the same persistent store as
    /// `parent`. With a private and a shared store loaded, a new fill-up for a
    /// vehicle that lives in the shared store must be assigned there too, or
    /// Core Data refuses to relate them. Harmless with a single store.
    func insert(_ object: NSManagedObject, alongside parent: NSManagedObject) {
        if parent.managedObjectContext == nil { insert(parent) }
        if object.managedObjectContext == nil { insert(object) }
        if let store = parent.objectID.persistentStore, !parent.objectID.isTemporaryID {
            assign(object, to: store)
        }
    }

    /// Save only when there is something to save.
    func saveIfNeeded() throws {
        if hasChanges { try save() }
    }
}

public extension NSManagedObjectContext {
    /// Deletes every object of a type one by one, so delete rules run and the
    /// CloudKit mirror sees each deletion (a batch delete would bypass both).
    func deleteAll<T: NSManagedObject>(_ type: T.Type) throws {
        for object in try fetch(type) { delete(object) }
    }
}

extension NSManagedObject {
    /// SwiftData inserted related objects automatically; Core Data instead
    /// throws when an inserted object is related to one with no context. The
    /// convenience initializers call this so `FillUp(vehicle: v, location:
    /// GasLocation(...))` keeps working: anything related that has no context
    /// yet joins this object's context.
    func adoptRelated(_ objects: NSManagedObject?...) {
        guard let context = managedObjectContext else { return }
        for object in objects {
            if let object, object.managedObjectContext == nil { context.insert(object) }
        }
    }
}

// MARK: - Nil-tolerant reads for non-optional attributes

extension NSManagedObject {
    /// Once an object has been deleted and saved, Core Data hands back nil for
    /// every attribute. SwiftData kept the last values readable, and SwiftUI
    /// still compares the old rows while a list animates the deletion, so the
    /// non-optional String / Date / UUID properties read through these instead
    /// of `@NSManaged` and fall back to a harmless default rather than trapping.
    func stringValue(forKey key: String) -> String {
        value(forKey: key) as? String ?? ""
    }

    func dateValue(forKey key: String) -> Date {
        value(forKey: key) as? Date ?? .distantPast
    }

    func uuidValue(forKey key: String) -> UUID {
        value(forKey: key) as? UUID ?? fallbackIdentifier
    }

    /// A stable stand-in identifier for an object whose attributes are gone,
    /// derived from its object ID so `Identifiable` and `Hashable` stay
    /// consistent for the same instance.
    private var fallbackIdentifier: UUID {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in objectID.uriRepresentation().absoluteString.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        let hi = hash, lo = hash.byteSwapped
        return UUID(uuid: (
            UInt8(truncatingIfNeeded: hi >> 56), UInt8(truncatingIfNeeded: hi >> 48), UInt8(truncatingIfNeeded: hi >> 40), UInt8(truncatingIfNeeded: hi >> 32),
            UInt8(truncatingIfNeeded: hi >> 24), UInt8(truncatingIfNeeded: hi >> 16), UInt8(truncatingIfNeeded: hi >> 8), UInt8(truncatingIfNeeded: hi),
            UInt8(truncatingIfNeeded: lo >> 56), UInt8(truncatingIfNeeded: lo >> 48), UInt8(truncatingIfNeeded: lo >> 40), UInt8(truncatingIfNeeded: lo >> 32),
            UInt8(truncatingIfNeeded: lo >> 24), UInt8(truncatingIfNeeded: lo >> 16), UInt8(truncatingIfNeeded: lo >> 8), UInt8(truncatingIfNeeded: lo)
        ))
    }
}
