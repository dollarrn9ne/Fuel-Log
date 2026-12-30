import Foundation
import CoreData
import SwiftUI
import UniformTypeIdentifiers
import FuelLogShared

// MARK: - JSON Backup Document

struct JSONDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        .init(regularFileWithContents: data)
    }
}

// MARK: - Backup Payload

struct BackupEnvelope: Codable {
    var formatVersion: Int
    var createdAt: Date
    var appVersion: String
    var vehicles: [BackupVehicle]
    var gasLocations: [BackupGasLocation]
    var tripCategories: [BackupTripCategory]
    /// Home charging rate plans. Optional so older backups still decode, and a
    /// restore from one leaves the plans on the device alone.
    var ratePlans: [RatePlan]?
    /// Synced preferences (see SettingsSync). Optional so older backups still
    /// decode, and a restore from one leaves this device's settings alone.
    var settings: [String: SyncedSettingValue]?
    /// Trips logged without a vehicle. A restore deletes every trip, so these
    /// were lost before 2027.2.1. Optional so older backups still decode.
    var looseTrips: [BackupTrip]?
}

struct BackupVehicle: Codable {
    var id: UUID
    var name: String
    var make: String
    var model: String
    var year: Int?
    var photoData: Data?
    var fuelTypeRaw: String
    var odometerUnitRaw: String
    var fuelUnitRaw: String
    var efficiencyUnitRaw: String
    var currencyRaw: String
    /// Optional so backups predating vehicle-level fuel grades still decode.
    var defaultGradeRaw: String?
    var customGradeLabel: String?
    var tankCapacity: Double?
    var batteryCapacity: Double?
    /// Optional so backups written before AdBlue / DEF tracking still decode.
    var usesAdBlue: Bool?
    var adBlueCapacity: Double?
    /// Optional so backups written before VIN support still decode.
    var vin: String?
    var maintenanceInterval: Double
    var maintenanceIntervalMonths: Double
    /// Optional so backups written before extra schedules still decode.
    var maintenanceSchedulesJSON: String?
    var purchaseDate: Date?
    var purchasePrice: Double?
    var currentValue: Double?
    /// Optional so backups written before fuel budgets still decode.
    var monthlyBudget: Double?
    var monthlyChargingBudget: Double?
    var isArchived: Bool
    var fillUps: [BackupFillUp]
    var services: [BackupService]
    var trips: [BackupTrip]
    /// Optional so backups written before vehicle documents still decode.
    var documents: [BackupDocument]?
    /// Optional so backups written before expenses and plates still decode.
    var expenses: [BackupExpense]?
    var licensePlate: String?
    var secondFuelRaw: String?
    var secondFuelUnitRaw: String?
    var secondTankCapacity: Double?
    var oldOdometerReading: Double?
    var newOdometerReading: Double?
    var odometerReplacedOn: Date?
    var tireSets: [BackupTireSet]?
}

struct BackupTireSet: Codable {
    var id: UUID
    var name: String
    var kindRaw: String
    var size: String
    var notes: String
    var purchaseDate: Date?
    var earlierDistance: Double
    var mountsJSON: String
    var isRetired: Bool

    init(_ tires: VehicleTireSet) {
        id = tires.id; name = tires.name; kindRaw = tires.kindRaw; size = tires.size; notes = tires.notes
        purchaseDate = tires.purchaseDate; earlierDistance = tires.earlierDistance
        mountsJSON = tires.mountsJSON; isRetired = tires.isRetired
    }

    func makeTireSet(for vehicle: Vehicle) -> VehicleTireSet {
        let tires = VehicleTireSet(id: id, kind: .summer, name: name, vehicle: vehicle)
        tires.kindRaw = kindRaw
        tires.size = size
        tires.notes = notes
        tires.purchaseDate = purchaseDate
        tires.earlierDistance = earlierDistance
        tires.mountsJSON = mountsJSON
        tires.isRetired = isRetired
        return tires
    }
}

struct BackupExpense: Codable {
    var id: UUID
    var date: Date
    var amount: Double
    var categoryRaw: String
    var name: String
    var notes: String
    var odometer: Double?
    var repeatRaw: String?
    var repeatEndDate: Date?
    var receiptData: Data?
    var pdfData: Data? = nil
}

struct BackupDocument: Codable {
    var id: UUID
    var kindRaw: String
    var name: String
    var expiryDate: Date
    var notes: String
    var reminderDays: Int
    var photoData: Data?
    var pdfData: Data?

    /// Without files it is small enough for a line of the CSV.
    init(_ document: VehicleDocument, includesFiles: Bool = true) {
        id = document.id; kindRaw = document.kindRaw; name = document.name; expiryDate = document.expiryDate
        notes = document.notes; reminderDays = Int(document.reminderDays)
        if includesFiles { photoData = document.photoData; pdfData = document.pdfData }
    }

    func makeDocument(for vehicle: Vehicle) -> VehicleDocument {
        let document = VehicleDocument(
            id: id, kind: DocumentKind(rawValue: kindRaw) ?? .other, name: name,
            expiryDate: expiryDate, notes: notes, reminderDays: reminderDays, photoData: photoData, vehicle: vehicle
        )
        document.pdfData = pdfData
        return document
    }
}

struct BackupFillUp: Codable {
    var id: UUID
    var date: Date
    var odometer: Double?
    var volume: Double
    var pricePerUnit: Double
    var isFullTank: Bool
    var notes: String
    var unitRaw: String
    /// Optional so backups written before fuel grades existed still decode.
    var gradeRaw: String?
    var customGradeLabel: String?
    var locationID: UUID?
    var receiptData: Data?
    var pdfData: Data? = nil
    // EV charging session details. Optional so backups written before they
    // existed still decode.
    var chargerTypeRaw: String?
    var startSoC: Double?
    var endSoC: Double?
    var durationMinutes: Int?
    var sessionFee: Double?
    var ratePlanName: String?
    var offPeakKWh: Double?
    /// Optional so older backups still decode.
    var missedPrevious: Bool?
}

struct BackupService: Codable {
    var id: UUID
    var date: Date
    var odometer: Double
    var typeRaw: String
    var cost: Double
    var notes: String
    var locationID: UUID?
    var receiptData: Data?
    var pdfData: Data? = nil
    var volume: Double?
    var filledToFull: Bool?
}

struct BackupGasLocation: Codable {
    var id: UUID
    var name: String
    var latitude: Double
    var longitude: Double
}

struct BackupTripCategory: Codable {
    var id: UUID
    var name: String
    /// Optional so older backups still decode.
    var mileageRate: Double?
    var mileageRateUnitRaw: String?
}

struct BackupTrip: Codable {
    var id: UUID
    var name: String
    var startDate: Date
    var endDate: Date
    var startOdometer: Double?
    var endOdometer: Double?
    var categoryID: UUID?

    init(_ trip: Trip) {
        id = trip.id; name = trip.name; startDate = trip.startDate; endDate = trip.endDate
        startOdometer = trip.startOdometer; endOdometer = trip.endOdometer; categoryID = trip.category?.id
    }

    func makeTrip(for vehicle: Vehicle?, categories: [UUID: TripCategory]) -> Trip {
        Trip(id: id, name: name, startDate: startDate, endDate: endDate, startOdometer: startOdometer, endOdometer: endOdometer,
             category: categoryID.flatMap { categories[$0] }, vehicle: vehicle)
    }
}

// MARK: - Backup Engine

enum BackupError: LocalizedError {
    case unsupportedFormat
    case invalidData
    case sharedVehicles

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat:
            return String(localized: "This backup file is not supported by this version of Fuel Log.")
        case .invalidData:
            return String(localized: "The backup file could not be read. It may be corrupted.")
        case .sharedVehicles:
            return String(localized: "Restoring a backup replaces every vehicle, including the ones shared with your family, which would remove them for everyone. Stop sharing them first, then restore.")
        }
    }
}

@MainActor
enum FullBackup {
    static let currentFormatVersion = 1

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .custom { date, enc in
            var container = enc.singleValueContainer()
            try container.encode(date.timeIntervalSince1970)
        }
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { dec in
            let container = try dec.singleValueContainer()
            return Date(timeIntervalSince1970: try container.decode(Double.self))
        }
        return decoder
    }

    static func exportData(context: NSManagedObjectContext) throws -> Data {
        let vehicles = try context.fetch(Vehicle.self, sortBy: [NSSortDescriptor(key: "name", ascending: true)])
        let gasLocations = try context.fetch(GasLocation.self, sortBy: [NSSortDescriptor(key: "name", ascending: true)])
        let categories = try context.fetch(TripCategory.self, sortBy: [NSSortDescriptor(key: "name", ascending: true)])

        let envelope = BackupEnvelope(
            formatVersion: currentFormatVersion,
            createdAt: Date(),
            appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0",
            vehicles: vehicles.map { v in
                BackupVehicle(
                    id: v.id, name: v.name, make: v.make, model: v.model, year: v.year, photoData: v.photoData,
                    fuelTypeRaw: v.fuelTypeRaw, odometerUnitRaw: v.odometerUnitRaw, fuelUnitRaw: v.fuelUnitRaw,
                    efficiencyUnitRaw: v.efficiencyUnitRaw, currencyRaw: v.currencyRaw,
                    defaultGradeRaw: v.defaultGradeRaw, customGradeLabel: v.customGradeLabel,
                    tankCapacity: v.tankCapacity, batteryCapacity: v.batteryCapacity,
                    usesAdBlue: v.usesAdBlue, adBlueCapacity: v.adBlueCapacity, vin: v.vin,
                    maintenanceInterval: v.maintenanceInterval, maintenanceIntervalMonths: v.maintenanceIntervalMonths,
                    maintenanceSchedulesJSON: v.maintenanceSchedulesJSON,
                    purchaseDate: v.purchaseDate, purchasePrice: v.purchasePrice, currentValue: v.currentValue,
                    monthlyBudget: v.monthlyBudget, monthlyChargingBudget: v.monthlyChargingBudget,
                    isArchived: v.isArchived,
                    fillUps: (v.fillUps ?? []).sorted(by: FillUp.isEarlier).map { f in
                        BackupFillUp(id: f.id, date: f.date, odometer: f.odometer, volume: f.volume, pricePerUnit: f.pricePerUnit,
                                     isFullTank: f.isFullTank, notes: f.notes, unitRaw: f.unitRaw, gradeRaw: f.gradeRaw,
                                     customGradeLabel: f.customGradeLabel,
                                     locationID: f.location?.id, receiptData: f.receiptData, pdfData: f.pdfData,
                                     chargerTypeRaw: f.chargerTypeRaw, startSoC: f.startSoC, endSoC: f.endSoC,
                                     durationMinutes: f.durationMinutes, sessionFee: f.sessionFee,
                                     ratePlanName: f.ratePlanName, offPeakKWh: f.offPeakKWh, missedPrevious: f.missedPrevious)
                    },
                    services: (v.services ?? []).sorted { $0.date < $1.date }.map { s in
                        BackupService(id: s.id, date: s.date, odometer: s.odometer, typeRaw: s.typeRaw, cost: s.cost,
                                      notes: s.notes, locationID: s.location?.id, receiptData: s.receiptData, pdfData: s.pdfData, volume: s.volume, filledToFull: s.filledToFull)
                    },
                    trips: (v.trips ?? []).sorted { $0.startDate < $1.startDate }.map { BackupTrip($0) },
                    documents: v.documentsByExpiry.map { BackupDocument($0) },
                    expenses: (v.expenses ?? []).sorted { $0.date < $1.date }.map { e in
                        BackupExpense(id: e.id, date: e.date, amount: e.amount, categoryRaw: e.categoryRaw, name: e.name,
                                      notes: e.notes, odometer: e.odometer, repeatRaw: e.repeatRaw,
                                      repeatEndDate: e.repeatEndDate, receiptData: e.receiptData, pdfData: e.pdfData)
                    },
                    licensePlate: v.licensePlate,
                    secondFuelRaw: v.secondFuelRaw,
                    secondFuelUnitRaw: v.secondFuelUnitRaw,
                    secondTankCapacity: v.secondTankCapacity,
                    oldOdometerReading: v.oldOdometerReading,
                    newOdometerReading: v.newOdometerReading,
                    odometerReplacedOn: v.odometerReplacedOn,
                    tireSets: (v.tireSets ?? []).map { BackupTireSet($0) }
                )
            },
            gasLocations: gasLocations.map { BackupGasLocation(id: $0.id, name: $0.name, latitude: $0.latitude, longitude: $0.longitude) },
            tripCategories: categories.map { BackupTripCategory(id: $0.id, name: $0.name, mileageRate: $0.mileageRate, mileageRateUnitRaw: $0.mileageRateUnitRaw) },
            ratePlans: RatePlanStore.load(),
            settings: SettingsSync.backupSnapshot(),
            looseTrips: try context.fetch(Trip.self).filter { $0.vehicle == nil }.sorted { $0.startDate < $1.startDate }.map { BackupTrip($0) }
        )
        return try encoder.encode(envelope)
    }

    /// Where the pre-restore snapshot is parked. Left behind if a restore fails
    /// so the data is recoverable by hand even if the app is killed mid-way.
    static var safetyCopyURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first?.appendingPathComponent("PreRestoreSafetyCopy.json")
    }

    /// The snapshot left behind by a restore that didn't finish, if there is one.
    ///
    /// Its presence at launch is the signal that a restore failed part way: the
    /// file is written before the deletes and removed only on success.
    static var pendingSafetyCopy: Data? {
        guard let url = safetyCopyURL, FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try? Data(contentsOf: url)
    }

    /// Throws the snapshot away, for when the user would rather keep what's
    /// currently in the app than roll back to it.
    static func discardSafetyCopy() {
        guard let url = safetyCopyURL else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// Restores a backup, replacing everything currently stored.
    ///
    /// The deletes below are batch operations that hit the store immediately, so
    /// once they run there is nothing to fall back on if the rebuild then fails.
    /// The current contents are therefore snapshotted first: kept in memory to
    /// roll back from, and written to disk so a crash mid-restore is still
    /// recoverable. The file is removed once the restore succeeds.
    ///
    /// Decoding happens before any of that, so a corrupt or future-format file
    /// throws without touching the store at all.
    @discardableResult
    static func restore(from data: Data, context: NSManagedObjectContext) throws -> Int {
        let envelope = try decodeEnvelope(from: data)
        // The rebuild below deletes in every store and re-inserts privately, so
        // a shared vehicle would vanish from its share for the whole family
        // (or, for a participant, the owner's car would be deleted). Refuse
        // while anything is shared, using fresh share state rather than the
        // debounced cache.
        FamilySharing.shared.refresh()
        guard FamilySharing.shared.shareByVehicleID.isEmpty else { throw BackupError.sharedVehicles }
        let safetyCopy = try? exportData(context: context)
        // Never overwrite an existing snapshot. If one is already on disk then an
        // earlier restore failed and this call is most likely the recovery
        // attempt - writing now would replace the good copy with the broken state
        // it is trying to undo, and a second failure would leave nothing to
        // return to.
        if let safetyCopy, let url = safetyCopyURL,
           !FileManager.default.fileExists(atPath: url.path) {
            try? safetyCopy.write(to: url, options: .atomic)
        }

        do {
            try apply(envelope, context: context)
        } catch {
            // Put back what was there. Best effort: if this fails too, the file
            // written above is the remaining route back.
            if let safetyCopy, let previous = try? decodeEnvelope(from: safetyCopy) {
                try? apply(previous, context: context)
            }
            throw error
        }

        if let url = safetyCopyURL { try? FileManager.default.removeItem(at: url) }
        if let settings = envelope.settings { SettingsSync.restore(settings) }
        return envelope.vehicles.count
    }

    private static func decodeEnvelope(from data: Data) throws -> BackupEnvelope {
        let envelope: BackupEnvelope
        do {
            envelope = try decoder.decode(BackupEnvelope.self, from: data)
        } catch {
            throw BackupError.invalidData
        }
        guard envelope.formatVersion == currentFormatVersion else { throw BackupError.unsupportedFormat }
        return envelope
    }

    /// Replaces the store's contents with the envelope's. Assumes the caller has
    /// already decoded and snapshotted.
    private static func apply(_ envelope: BackupEnvelope, context: NSManagedObjectContext) throws {
        try context.deleteAll(Vehicle.self)
        try context.deleteAll(Trip.self)
        try context.deleteAll(TripCategory.self)
        try context.deleteAll(GasLocation.self)

        var gasLocations: [UUID: GasLocation] = [:]
        for gl in envelope.gasLocations {
            let object = GasLocation(id: gl.id, name: gl.name, latitude: gl.latitude, longitude: gl.longitude)
            context.insert(object)
            gasLocations[gl.id] = object
        }

        var categories: [UUID: TripCategory] = [:]
        if let plans = envelope.ratePlans { RatePlanStore.replaceAll(plans) }
        for c in envelope.tripCategories {
            let object = TripCategory(id: c.id, name: c.name)
            object.mileageRate = c.mileageRate
            object.mileageRateUnitRaw = c.mileageRateUnitRaw
            context.insert(object)
            categories[c.id] = object
        }

        for vehicle in envelope.vehicles {
            let object = Vehicle(
                id: vehicle.id, name: vehicle.name, make: vehicle.make, model: vehicle.model, year: vehicle.year,
                fuelType: FuelType(rawValue: vehicle.fuelTypeRaw) ?? .gas,
                odometerUnit: OdometerUnit(rawValue: vehicle.odometerUnitRaw) ?? .miles,
                fuelUnit: FuelUnit(rawValue: vehicle.fuelUnitRaw) ?? .gallons,
                efficiencyUnit: EfficiencyUnit(rawValue: vehicle.efficiencyUnitRaw) ?? .mpgUS,
                currency: Currency(rawValue: vehicle.currencyRaw) ?? .usd,
                tankCapacity: vehicle.tankCapacity, batteryCapacity: vehicle.batteryCapacity
            )
            object.photoData = vehicle.photoData
            object.defaultGradeRaw = vehicle.defaultGradeRaw
            object.customGradeLabel = vehicle.customGradeLabel
            object.maintenanceInterval = vehicle.maintenanceInterval
            object.maintenanceIntervalMonths = vehicle.maintenanceIntervalMonths
            object.maintenanceSchedulesJSON = vehicle.maintenanceSchedulesJSON
            object.purchaseDate = vehicle.purchaseDate
            object.purchasePrice = vehicle.purchasePrice
            object.currentValue = vehicle.currentValue
            object.monthlyBudget = vehicle.monthlyBudget
            object.monthlyChargingBudget = vehicle.monthlyChargingBudget
            object.isArchived = vehicle.isArchived
            object.usesAdBlue = vehicle.usesAdBlue ?? false
            object.adBlueCapacity = vehicle.adBlueCapacity
            object.vin = vehicle.vin
            object.licensePlate = vehicle.licensePlate
            object.secondFuelRaw = vehicle.secondFuelRaw
            object.secondFuelUnitRaw = vehicle.secondFuelUnitRaw
            object.secondTankCapacity = vehicle.secondTankCapacity
            object.oldOdometerReading = vehicle.oldOdometerReading
            object.newOdometerReading = vehicle.newOdometerReading
            object.odometerReplacedOn = vehicle.odometerReplacedOn
            context.insert(object)

            for fillUp in vehicle.fillUps {
                let restoredFillUp = FillUp(
                    id: fillUp.id, date: fillUp.date, odometer: fillUp.odometer, volume: fillUp.volume,
                    pricePerUnit: fillUp.pricePerUnit, isFullTank: fillUp.isFullTank, notes: fillUp.notes,
                    unit: FuelUnit(rawValue: fillUp.unitRaw) ?? .gallons,
                    grade: fillUp.gradeRaw.flatMap { FuelGrade(rawValue: $0) },
                    vehicle: object, location: fillUp.locationID.flatMap { gasLocations[$0] },
                    receiptData: fillUp.receiptData,
                    chargerType: fillUp.chargerTypeRaw.flatMap { ChargerType(rawValue: $0) },
                    startSoC: fillUp.startSoC, endSoC: fillUp.endSoC,
                    durationMinutes: fillUp.durationMinutes, sessionFee: fillUp.sessionFee,
                    ratePlanName: fillUp.ratePlanName, offPeakKWh: fillUp.offPeakKWh
                )
                restoredFillUp.customGradeLabel = fillUp.customGradeLabel
                restoredFillUp.pdfData = fillUp.pdfData
                restoredFillUp.missedPrevious = fillUp.missedPrevious ?? false
                context.insert(restoredFillUp)
            }
            for service in vehicle.services {
                let restoredService = ServiceRecord(
                    id: service.id, date: service.date, odometer: service.odometer,
                    type: ServiceType(rawValue: service.typeRaw) ?? .general, cost: service.cost,
                    notes: service.notes, vehicle: object, location: service.locationID.flatMap { gasLocations[$0] },
                    receiptData: service.receiptData, volume: service.volume, filledToFull: service.filledToFull
                )
                restoredService.pdfData = service.pdfData
                context.insert(restoredService)
            }
            for trip in vehicle.trips {
                context.insert(trip.makeTrip(for: object, categories: categories))
            }
            for document in vehicle.documents ?? [] {
                context.insert(document.makeDocument(for: object))
            }
            for tires in vehicle.tireSets ?? [] {
                context.insert(tires.makeTireSet(for: object))
            }
            for expense in vehicle.expenses ?? [] {
                let restored = VehicleExpense(
                    id: expense.id, date: expense.date, amount: expense.amount, category: .other, name: expense.name,
                    notes: expense.notes, odometer: expense.odometer, repeatEndDate: expense.repeatEndDate,
                    receiptData: expense.receiptData, vehicle: object
                )
                // Raw values, so a kind this version doesn't know survives.
                restored.categoryRaw = expense.categoryRaw
                restored.repeatRaw = expense.repeatRaw
                restored.pdfData = expense.pdfData
                context.insert(restored)
            }
        }

        for trip in envelope.looseTrips ?? [] {
            context.insert(trip.makeTrip(for: nil, categories: categories))
        }

        try context.save()
    }
}
