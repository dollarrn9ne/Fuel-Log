import CoreData
import Foundation

/// The Core Data model behind Fuel Log's store, written out by hand so the app
/// can open the store with `NSPersistentCloudKitContainer` (needed for CKShare
/// family sharing, which SwiftData does not expose) on iOS 18.
///
/// It must stay identical to what SwiftData derives from the `@Model` classes:
/// the on-disk store and the CloudKit `CD_*` record types were created by
/// SwiftData, and Core Data decides compatibility by comparing per-entity
/// version hashes. `CoreDataModelParityTests` asserts the hashes match the
/// SwiftData-derived model and that the real store opens without migration.
/// If you change a model class, change this file the same way, then run that
/// test.
///
/// Version hashes depend on property names, types, optionality, to-many /
/// ordering / delete rules, inverses and external-storage flags. Default
/// values do not affect them but are kept so inserts validate.
public enum FuelLogManagedObjectModel {
    /// One model per process. Core Data requires every stack in a process to
    /// share the same `NSManagedObjectModel` instance when it manages the same
    /// `NSManagedObject` subclasses, so never build a second copy.
    public static let shared: NSManagedObjectModel = makeModel()

    public static let defaultConfigurationName = "default"

    // MARK: Entity names

    public static let vehicleEntityName = "Vehicle"
    public static let fillUpEntityName = "FillUp"
    public static let serviceRecordEntityName = "ServiceRecord"
    public static let gasLocationEntityName = "GasLocation"
    public static let tripEntityName = "Trip"
    public static let tripCategoryEntityName = "TripCategory"
    public static let shareTokenEntityName = "ShareToken"
    public static let vehicleDocumentEntityName = "VehicleDocument"
    public static let vehicleExpenseEntityName = "VehicleExpense"
    public static let tireSetEntityName = "VehicleTireSet"

    /// Swift classes the entities map to.
    static let managedObjectClassNames: [String: String] = [
        vehicleEntityName: NSStringFromClass(Vehicle.self),
        fillUpEntityName: NSStringFromClass(FillUp.self),
        serviceRecordEntityName: NSStringFromClass(ServiceRecord.self),
        gasLocationEntityName: NSStringFromClass(GasLocation.self),
        tripEntityName: NSStringFromClass(Trip.self),
        tripCategoryEntityName: NSStringFromClass(TripCategory.self),
        shareTokenEntityName: NSStringFromClass(ShareToken.self),
        vehicleDocumentEntityName: NSStringFromClass(VehicleDocument.self),
        vehicleExpenseEntityName: NSStringFromClass(VehicleExpense.self),
        tireSetEntityName: NSStringFromClass(VehicleTireSet.self),
    ]

    /// Entity description from the shared model, for the convenience
    /// initializers (`Vehicle(name:)` and friends) that create objects before
    /// a context inserts them.
    public static func entity(named name: String) -> NSEntityDescription {
        guard let entity = shared.entitiesByName[name] else {
            preconditionFailure("No entity named \(name) in FuelLogManagedObjectModel")
        }
        return entity
    }

    // MARK: Builder

    static func makeModel() -> NSManagedObjectModel {
        let vehicle = NSEntityDescription(name: vehicleEntityName)
        let fillUp = NSEntityDescription(name: fillUpEntityName)
        let service = NSEntityDescription(name: serviceRecordEntityName)
        let location = NSEntityDescription(name: gasLocationEntityName)
        let trip = NSEntityDescription(name: tripEntityName)
        let category = NSEntityDescription(name: tripCategoryEntityName)
        let shareToken = NSEntityDescription(name: shareTokenEntityName)
        let document = NSEntityDescription(name: vehicleDocumentEntityName)
        let expense = NSEntityDescription(name: vehicleExpenseEntityName)
        let tireSet = NSEntityDescription(name: tireSetEntityName)

        // Vehicle
        vehicle.properties = [
            .uuid("id"),
            .string("name", default: ""),
            .string("make", default: ""),
            .string("model", default: ""),
            .integer64("year", optional: true),
            .binary("photoData", optional: true, external: true),
            .string("fuelTypeRaw", default: "Gasoline"),
            .string("odometerUnitRaw", default: "Miles"),
            .string("fuelUnitRaw", default: "Gallons"),
            .string("efficiencyUnitRaw", default: "MPG (US)"),
            .string("currencyRaw", default: "USD"),
            .string("defaultGradeRaw", optional: true),
            .string("customGradeLabel", optional: true),
            .double("tankCapacity", optional: true),
            .double("batteryCapacity", optional: true),
            .bool("usesAdBlue", default: false),
            .double("adBlueCapacity", optional: true),
            .string("vin", optional: true),
            .double("maintenanceInterval", default: 5000),
            .double("maintenanceIntervalMonths", default: 6),
            .string("maintenanceSchedulesJSON", optional: true),
            .date("purchaseDate", optional: true),
            .double("purchasePrice", optional: true),
            .double("currentValue", optional: true),
            .bool("isArchived", default: false),
            // Added 2026-12-15 (fuel budget). Optional, so existing stores pick it up
            // with a lightweight migration and older builds ignore the CloudKit field.
            .double("monthlyBudget", optional: true),
            // Added 2026-12-15 (split budgets): the charging target for EVs and
            // plug-in hybrids; monthlyBudget stays the fuel one.
            .double("monthlyChargingBudget", optional: true),
            // Added 2026-12-28.
            .string("licensePlate", optional: true),
            // A second tank of LPG or natural gas beside the petrol one.
            .string("secondFuelRaw", optional: true),
            .string("secondFuelUnitRaw", optional: true),
            .double("secondTankCapacity", optional: true),
            // A replaced odometer: what the old one ended on, what the new one
            // started from, and when.
            .double("oldOdometerReading", optional: true),
            .double("newOdometerReading", optional: true),
            .date("odometerReplacedOn", optional: true),
        ]

        // FillUp
        fillUp.properties = [
            .uuid("id"),
            .date("date"),
            .double("odometer", optional: true),
            .double("volume", default: 0),
            .double("pricePerUnit", default: 0),
            .bool("isFullTank", default: true),
            .string("notes", default: ""),
            .string("unitRaw", default: "Gallons"),
            .string("gradeRaw", optional: true),
            .string("customGradeLabel", optional: true),
            .string("chargerTypeRaw", optional: true),
            .double("startSoC", optional: true),
            .double("endSoC", optional: true),
            .integer64("durationMinutes", optional: true),
            .double("sessionFee", optional: true),
            .string("ratePlanName", optional: true),
            .double("offPeakKWh", optional: true),
            // Added 2026-12-28: fuel bought before this fill-up was never logged.
            .bool("missedPrevious", default: false),
            .binary("pdfData", optional: true, external: true),
            .binary("receiptData", optional: true, external: true),
        ]

        // ServiceRecord
        service.properties = [
            .uuid("id"),
            .date("date"),
            .double("odometer", default: 0),
            .string("typeRaw", default: "General"),
            .double("cost", default: 0),
            .string("notes", default: ""),
            .double("volume", optional: true),
            .bool("filledToFull", optional: true),
            .binary("receiptData", optional: true, external: true),
            .binary("pdfData", optional: true, external: true),
        ]

        // GasLocation
        location.properties = [
            .uuid("id"),
            .string("name", default: ""),
            .double("latitude", default: 0),
            .double("longitude", default: 0),
        ]

        // Trip
        trip.properties = [
            .uuid("id"),
            .string("name", default: ""),
            .date("startDate"),
            .date("endDate"),
            .double("startOdometer", optional: true),
            .double("endOdometer", optional: true),
        ]

        // TripCategory
        category.properties = [
            .uuid("id"),
            .string("name", default: ""),
            // Added 2026-12-28: what a mile or kilometre of this kind of trip
            // is worth, and which of the two the rate is for.
            .double("mileageRate", optional: true),
            .string("mileageRateUnitRaw", optional: true),
        ]

        // ShareToken (relay sharing for App Clip borrowers; no relationships)
        shareToken.properties = [
            .uuid("id"),
            .uuid("token"),
            .uuid("vehicleID"),
            .string("vehicleName", default: ""),
            .date("createdAt"),
            .bool("isActive", default: true),
        ]

        // VehicleDocument. Added 2026-12-16 (document expiry reminders): a new
        // entity is additive, so existing stores migrate lightly and CloudKit
        // gains a CD_VehicleDocument record type (deploy it to Production
        // before release). The photo is external binary, like receipts.
        document.properties = [
            .uuid("id"),
            .string("kindRaw", default: "Insurance"),
            .string("name", default: ""),
            .date("expiryDate"),
            .string("notes", default: ""),
            .integer64("reminderDays", default: 30),
            .binary("photoData", optional: true, external: true),
            .binary("pdfData", optional: true, external: true),
        ]

        // VehicleExpense. Added 2026-12-28 (parking, tolls, insurance...): a new
        // entity, so additive like VehicleDocument; CloudKit gains a
        // CD_VehicleExpense record type (deploy it to Production before release).
        expense.properties = [
            .uuid("id"),
            .date("date"),
            .double("amount", default: 0),
            .string("categoryRaw", default: "Other"),
            .string("name", default: ""),
            .string("notes", default: ""),
            .double("odometer", optional: true),
            .string("repeatRaw", optional: true),
            .date("repeatEndDate", optional: true),
            .binary("receiptData", optional: true, external: true),
            .binary("pdfData", optional: true, external: true),
        ]

        // VehicleTireSet. Added 2026-12-28; additive, CloudKit gains a
        // CD_VehicleTireSet record type.
        tireSet.properties = [
            .uuid("id"),
            .string("name", default: ""),
            .string("kindRaw", default: "Summer"),
            .string("size", default: ""),
            .string("notes", default: ""),
            .date("purchaseDate", optional: true),
            .double("earlierDistance", default: 0),
            .string("mountsJSON", default: ""),
            .bool("isRetired", default: false),
        ]

        // Relationships. SwiftData's `@Relationship(deleteRule: .cascade)` on the
        // to-many side becomes cascade on that side and nullify on the to-one
        // inverse; `.nullify` is nullify on both.
        link(toMany: vehicle, "fillUps", cascade: true, toOne: fillUp, "vehicle")
        link(toMany: vehicle, "services", cascade: true, toOne: service, "vehicle")
        link(toMany: vehicle, "trips", cascade: true, toOne: trip, "vehicle")
        link(toMany: vehicle, "documents", cascade: true, toOne: document, "vehicle")
        link(toMany: vehicle, "expenses", cascade: true, toOne: expense, "vehicle")
        link(toMany: vehicle, "tireSets", cascade: true, toOne: tireSet, "vehicle")
        link(toMany: location, "fillUps", cascade: false, toOne: fillUp, "location")
        link(toMany: location, "services", cascade: false, toOne: service, "location")
        link(toMany: category, "trips", cascade: false, toOne: trip, "category")

        let entities = [vehicle, fillUp, service, location, trip, category, shareToken, document, expense, tireSet]
        for entity in entities {
            if let className = managedObjectClassNames[entity.name ?? ""] {
                entity.managedObjectClassName = className
            }
        }

        let model = NSManagedObjectModel()
        model.entities = entities
        model.setEntities(entities, forConfigurationName: defaultConfigurationName)
        model.versionIdentifiers = ["1.0.0"]
        return model
    }

    /// Wires a to-many relationship and its to-one inverse between two entities.
    private static func link(toMany owner: NSEntityDescription, _ manyName: String, cascade: Bool,
                             toOne child: NSEntityDescription, _ oneName: String) {
        let many = NSRelationshipDescription()
        many.name = manyName
        many.destinationEntity = child
        many.minCount = 0
        many.maxCount = 0
        many.isOrdered = false
        many.isOptional = true
        many.deleteRule = cascade ? .cascadeDeleteRule : .nullifyDeleteRule

        let one = NSRelationshipDescription()
        one.name = oneName
        one.destinationEntity = owner
        one.minCount = 0
        one.maxCount = 1
        one.isOptional = true
        one.deleteRule = .nullifyDeleteRule

        many.inverseRelationship = one
        one.inverseRelationship = many
        owner.properties.append(many)
        child.properties.append(one)
    }
}

// MARK: - Attribute helpers

private extension NSEntityDescription {
    convenience init(name: String) {
        self.init()
        self.name = name
    }
}

private extension NSPropertyDescription {
    static func attribute(_ name: String, _ type: NSAttributeType, optional: Bool, default defaultValue: Any?) -> NSAttributeDescription {
        let attribute = NSAttributeDescription()
        attribute.name = name
        attribute.attributeType = type
        attribute.isOptional = optional
        attribute.defaultValue = defaultValue
        return attribute
    }

    /// NSPersistentCloudKitContainer insists every non-optional attribute has
    /// a default. SwiftData gave UUID and Date attributes a placeholder default
    /// captured when the model was built; the initializers always set the real
    /// value, so these placeholders never reach a record.
    static func uuid(_ name: String) -> NSAttributeDescription {
        attribute(name, .UUIDAttributeType, optional: false, default: UUID())
    }

    static func string(_ name: String, optional: Bool = false, default defaultValue: String? = nil) -> NSAttributeDescription {
        attribute(name, .stringAttributeType, optional: optional, default: defaultValue)
    }

    static func double(_ name: String, optional: Bool = false, default defaultValue: Double? = nil) -> NSAttributeDescription {
        attribute(name, .doubleAttributeType, optional: optional, default: defaultValue)
    }

    static func integer64(_ name: String, optional: Bool = false, default defaultValue: Int? = nil) -> NSAttributeDescription {
        attribute(name, .integer64AttributeType, optional: optional, default: defaultValue)
    }

    static func bool(_ name: String, optional: Bool = false, default defaultValue: Bool? = nil) -> NSAttributeDescription {
        attribute(name, .booleanAttributeType, optional: optional, default: defaultValue)
    }

    static func date(_ name: String, optional: Bool = false) -> NSAttributeDescription {
        attribute(name, .dateAttributeType, optional: optional, default: optional ? nil : Date())
    }

    static func binary(_ name: String, optional: Bool, external: Bool) -> NSAttributeDescription {
        let attribute = attribute(name, .binaryDataAttributeType, optional: optional, default: nil)
        attribute.allowsExternalBinaryDataStorage = external
        return attribute
    }
}
