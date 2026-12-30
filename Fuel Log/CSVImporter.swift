import SwiftUI
import CoreData
import Combine
import FuelLogShared

/// A vehicle's own settings (not its logs), carried in a CSV as one `Vehicle`
/// row with the details as JSON in the last column. Without it an exported file
/// only knew each vehicle's *name*, so importing it elsewhere gave a vehicle with
/// every other detail - make, model, year, tank size, units, currency,
/// maintenance intervals, purchase info - back at its default.
///
/// Everything is optional so a partial or older file still loads, and unit
/// values are checked against their enums before they're applied. The photo is
/// left out: it would swamp the file.
struct VehicleCSVDetails: Codable {
    var make: String?
    var model: String?
    var year: Int?
    var fuelType: String?
    var odometerUnit: String?
    var fuelUnit: String?
    var efficiencyUnit: String?
    var currency: String?
    var defaultGrade: String?
    var customGradeLabel: String?
    var tankCapacity: Double?
    var batteryCapacity: Double?
    var usesAdBlue: Bool?
    var adBlueCapacity: Double?
    var vin: String?
    var maintenanceInterval: Double?
    var maintenanceIntervalMonths: Double?
    var maintenanceSchedulesJSON: String?
    var purchaseDate: Date?
    var purchasePrice: Double?
    var currentValue: Double?
    var monthlyBudget: Double?
    var monthlyChargingBudget: Double?
    var isArchived: Bool?
    var licensePlate: String?
    var secondFuel: String?
    var secondFuelUnit: String?
    var secondTankCapacity: Double?
    var oldOdometerReading: Double?
    var newOdometerReading: Double?
    var odometerReplacedOn: Date?

    init(vehicle v: Vehicle) {
        make = v.make; model = v.model; year = v.year
        fuelType = v.fuelTypeRaw; odometerUnit = v.odometerUnitRaw; fuelUnit = v.fuelUnitRaw
        efficiencyUnit = v.efficiencyUnitRaw; currency = v.currencyRaw
        defaultGrade = v.defaultGradeRaw; customGradeLabel = v.customGradeLabel
        tankCapacity = v.tankCapacity; batteryCapacity = v.batteryCapacity
        usesAdBlue = v.usesAdBlue; adBlueCapacity = v.adBlueCapacity; vin = v.vin
        maintenanceInterval = v.maintenanceInterval; maintenanceIntervalMonths = v.maintenanceIntervalMonths
        maintenanceSchedulesJSON = v.maintenanceSchedulesJSON
        purchaseDate = v.purchaseDate; purchasePrice = v.purchasePrice; currentValue = v.currentValue
        monthlyBudget = v.monthlyBudget; monthlyChargingBudget = v.monthlyChargingBudget
        isArchived = v.isArchived; licensePlate = v.licensePlate
        secondFuel = v.secondFuelRaw; secondFuelUnit = v.secondFuelUnitRaw; secondTankCapacity = v.secondTankCapacity
        oldOdometerReading = v.oldOdometerReading; newOdometerReading = v.newOdometerReading; odometerReplacedOn = v.odometerReplacedOn
    }

    /// The single CSV field holding these details.
    var csvField: String {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return (try? String(data: encoder.encode(self), encoding: .utf8)) ?? ""
    }

    init?(csvField: String) {
        guard !csvField.isEmpty, let data = csvField.data(using: .utf8) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let decoded = try? decoder.decode(VehicleCSVDetails.self, from: data) else { return nil }
        self = decoded
    }

    /// Writes these details onto `vehicle`. Unit and type values that don't match
    /// a known case are skipped rather than stored.
    func apply(to v: Vehicle) {
        if let make { v.make = make }
        if let model { v.model = model }
        if let year { v.year = year }
        if let fuelType, FuelType(rawValue: fuelType) != nil { v.fuelTypeRaw = fuelType }
        if let odometerUnit, OdometerUnit(rawValue: odometerUnit) != nil { v.odometerUnitRaw = odometerUnit }
        if let fuelUnit, FuelUnit(rawValue: fuelUnit) != nil { v.fuelUnitRaw = fuelUnit }
        if let efficiencyUnit, EfficiencyUnit(rawValue: efficiencyUnit) != nil { v.efficiencyUnitRaw = efficiencyUnit }
        if let currency, Currency(rawValue: currency) != nil { v.currencyRaw = currency }
        if let defaultGrade { v.defaultGradeRaw = defaultGrade }
        if let customGradeLabel { v.customGradeLabel = customGradeLabel }
        if let tankCapacity { v.tankCapacity = tankCapacity }
        if let batteryCapacity { v.batteryCapacity = batteryCapacity }
        if let usesAdBlue { v.usesAdBlue = usesAdBlue }
        if let adBlueCapacity { v.adBlueCapacity = adBlueCapacity }
        if let vin { v.vin = vin }
        if let maintenanceInterval { v.maintenanceInterval = maintenanceInterval }
        if let maintenanceIntervalMonths { v.maintenanceIntervalMonths = maintenanceIntervalMonths }
        if let maintenanceSchedulesJSON { v.maintenanceSchedulesJSON = maintenanceSchedulesJSON }
        if let purchaseDate { v.purchaseDate = purchaseDate }
        if let purchasePrice { v.purchasePrice = purchasePrice }
        if let currentValue { v.currentValue = currentValue }
        if let monthlyBudget { v.monthlyBudget = monthlyBudget }
        if let monthlyChargingBudget { v.monthlyChargingBudget = monthlyChargingBudget }
        if let isArchived { v.isArchived = isArchived }
        if let licensePlate { v.licensePlate = licensePlate }
        if let secondFuel { v.secondFuelRaw = secondFuel }
        if let secondFuelUnit { v.secondFuelUnitRaw = secondFuelUnit }
        if let secondTankCapacity { v.secondTankCapacity = secondTankCapacity }
        // Set directly: the file's logs are true totals already, so nothing is raised.
        if let oldOdometerReading { v.oldOdometerReading = oldOdometerReading }
        if let newOdometerReading { v.newOdometerReading = newOdometerReading }
        if let odometerReplacedOn { v.odometerReplacedOn = odometerReplacedOn }
    }
}

extension Vehicle {
    /// A vehicle nobody has filled in: no make, model, year, capacities or
    /// purchase info. One an earlier import created from a bare CSV is like this,
    /// so a later file that does carry its details may complete it - a vehicle
    /// the user has edited is never overwritten.
    var isBareFromImport: Bool {
        make.isEmpty && model.isEmpty && year == nil && tankCapacity == nil
            && batteryCapacity == nil && purchaseDate == nil && purchasePrice == nil
    }
}

@MainActor
class CSVImporter: ObservableObject {
    @Published var isImporting = false
    @Published var importProgress: Double = 0.0

    /// Index of the last column of a native export: a `Vehicle` row's settings as JSON
    /// (columns 1-18 are the logs, 19-20 a stop's coordinates).
    static let vehicleDetailsColumn = 20
    /// Trailing columns added 2026-12-28; older files simply end before them.
    static let missedPreviousColumn = 21, expenseNameColumn = 22, repeatColumn = 23, repeatEndColumn = 24, gradeNameColumn = 25

    /// One line of a CSV: every field quoted, ending with a newline.
    static func line(_ fields: [String]) -> String {
        fields.map { "\"\($0.replacingOccurrences(of: "\"", with: "\"\""))\"" }.joined(separator: ",") + "\n"
    }

    /// Existing vehicles a file's `Vehicle` rows filled in during the current import.
    /// Counted as imported work, so a file that only completes a vehicle isn't
    /// reported as "Nothing Imported".
    private var vehiclesCompleted = 0

    /// One expense as a line of the app's own CSV, ending with a newline. A
    /// repeating cost is a single line; its payments are worked out, not stored.
    static func exportRow(for expense: VehicleExpense, vehicleName: String, dateFormatter: DateFormatter) -> String {
        var fields = Array(repeating: "", count: gradeNameColumn + 1)
        fields[0] = vehicleName
        fields[1] = "Expense"
        fields[2] = dateFormatter.string(from: expense.date)
        fields[3] = expense.odometer?.odometerString ?? ""
        fields[4] = String(expense.amount)
        fields[5] = expense.categoryRaw
        fields[7] = expense.notes
        fields[expenseNameColumn] = expense.name
        fields[repeatColumn] = expense.repeatRaw ?? ""
        fields[repeatEndColumn] = expense.repeatEndDate.map { dateFormatter.string(from: $0) } ?? ""
        return line(fields)
    }

    /// Fill-ups, services, expenses and (non-placeholder) trips currently stored.
    /// Compared before and after an import to count what it actually added.
    private func recordCount(_ modelContext: NSManagedObjectContext) -> Int {
        let fillUps = (try? modelContext.count(of: FillUp.self)) ?? 0
        let services = (try? modelContext.count(of: ServiceRecord.self)) ?? 0
        let trips = ((try? modelContext.fetch(Trip.self)) ?? []).filter { !$0.name.hasPrefix("Since Day One") }.count
        let vehicles = (try? modelContext.count(of: Vehicle.self)) ?? 0
        let expenses = (try? modelContext.count(of: VehicleExpense.self)) ?? 0
        let tireSets = (try? modelContext.count(of: VehicleTireSet.self)) ?? 0
        let documents = (try? modelContext.count(of: VehicleDocument.self)) ?? 0
        return fillUps + services + trips + vehicles + expenses + tireSets + documents
    }

    /// Returns how many records the import added. Zero means nothing matched
    /// the chosen source's layout - callers should say so rather than show a
    /// success message, which is what used to happen (an import that matched
    /// nothing still ended in "Import Complete").
    @discardableResult
    func performImport(data: String, source: ImportSource, modelContext: NSManagedObjectContext) async -> Int {
        isImporting = true
        importProgress = 0.0
        let before = recordCount(modelContext)
        vehiclesCompleted = 0
        defer { isImporting = false }

        let rows = parseCSV(data)
        guard !rows.isEmpty else { return 0 }
        
        switch source {
        case .roadTrip:
            await importRoadTripCSV(rows, modelContext: modelContext)
        case .fuelly:
            await importFuellyCSV(rows, modelContext: modelContext)
        case .fuelio:
            await importFuelioCSV(rows, modelContext: modelContext)
        case .mileIQ:
            await importMileIQCSV(rows, modelContext: modelContext)
        case .none:
            if rows.first?.first == "Vehicle" {
                await importNativeCSV(rows, modelContext: modelContext)
            } else if data.contains("ROAD TRIP CSV") || rows.first?.first?.contains("ROAD TRIP CSV") == true {
                await importRoadTripCSV(rows, modelContext: modelContext)
            } else {
                let header = (rows.first ?? []).map { $0.lowercased() }.joined(separator: " ")
                if header.contains("car_name") || header.contains("car name") || header.contains("fuelup_date") || header.contains("fuelup date") || header.contains("cost/gallon") || header.contains("cost/litre") || header.contains("cost/liter") || (header.contains("filled up") && header.contains("gas brand")) {
                    await importFuellyCSV(rows, modelContext: modelContext)
                } else if data.contains("## Vehicle") || data.contains("## Log") || header.contains("fuel_amount") || header.contains("price_per_liter") {
                    await importFuelioCSV(rows, modelContext: modelContext)
                } else if header.contains("start location") || header.contains("end location") || header.contains("classification") || header.contains("purpose") {
                    await importMileIQCSV(rows, modelContext: modelContext)
                } else {
                    await importNativeCSV(rows, modelContext: modelContext)
                }
            }
        }

        let added = max(0, recordCount(modelContext) - before) + vehiclesCompleted
        // Stops with only a name (older exports, other apps' files) get their map
        // positions looked up in the background; the pins appear as they resolve.
        if added > 0 { LocationGeocoder.shared.fillMissingInBackground(modelContext: modelContext) }
        return added
    }
    
    private func parseFlexibleDate(_ dateStr: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        let formats: [String] = [
            "yyyy-MM-dd'T'HH:mm:ssZ", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy-MM-dd h:mm a", "yyyy-MM-dd", "yyyy-M-d H:mm:ss", "yyyy-M-d H:mm", "yyyy-M-d",
            "MM/dd/yyyy HH:mm:ss", "MM/dd/yyyy HH:mm", "MM/dd/yyyy h:mm a", "MM/dd/yyyy", "M/d/yyyy H:mm", "M/d/yyyy h:mm a", "M/d/yyyy",
            "MM/dd/yy HH:mm", "MM/dd/yy h:mm a", "M/d/yy H:mm", "M/d/yy h:mm a", "MM/dd/yy", "M/d/yy",
            "yyyy/MM/dd", "yyyy/M/d",
            "dd.MM.yyyy HH:mm", "dd.MM.yyyy", "dd.MM.yy HH:mm", "dd.MM.yy", "d.M.yyyy HH:mm", "d.M.yyyy"
        ]
        for format in formats {
            formatter.dateFormat = format
            if let d = formatter.date(from: dateStr) { return d }
        }
        return nil
    }

    private func importNativeCSV(_ rows: [[String]], modelContext: NSManagedObjectContext) async {
        guard rows.count > 1 else { return }
        let dateFormatter = DateFormatter()
        dateFormatter.dateStyle = .short; dateFormatter.timeStyle = .short
        
        var existingVehicles = (try? modelContext.fetch(Vehicle.self)) ?? []
        var existingLocations = (try? modelContext.fetch(GasLocation.self)) ?? []
        let totalRows = Double(rows.count - 1)
        // Records are matched only against what was here before, so two alike in
        // the file (two tolls in the same minute) both arrive.
        var added: Set<ObjectIdentifier> = []
        // A file with positions leaves one empty where it isn't known. Such a
        // stop stays apart from the same name elsewhere: it isn't that station.
        let hasPositions = rows.dropFirst().contains { $0.count > 19 && Double($0[18]) != nil && Double($0[19]) != nil }
        var unplacedLocations: Set<ObjectIdentifier> = []

        // What kind of energy each vehicle's fuel rows record, so a *new* vehicle is
        // created as electric (all kWh) or plug-in hybrid (kWh and fuel) rather than
        // the gas default - the CSV has no vehicle-type column of its own.
        var energyKinds: [String: (kWh: Int, fuel: Int)] = [:]
        for row in rows.dropFirst() where row.count >= 8 && row[1] == "Fuel" {
            var kinds = energyKinds[row[0]] ?? (0, 0)
            if row[5].lowercased().contains("kwh") { kinds.kWh += 1 } else { kinds.fuel += 1 }
            energyKinds[row[0]] = kinds
        }

        // `Vehicle` rows carry each vehicle's own settings (see VehicleCSVDetails), in the
        // last column. Gathered up front so they apply however the file is ordered.
        var vehicleDetails: [String: VehicleCSVDetails] = [:]
        for row in rows.dropFirst() where row.count > Self.vehicleDetailsColumn && row[1] == "Vehicle" {
            if let details = VehicleCSVDetails(csvField: row[Self.vehicleDetailsColumn]) { vehicleDetails[row[0]] = details }
        }

        // Vehicles with AdBlue / DEF top-up rows have the system, so a new one is a diesel that uses it.
        let adBlueVehicles = Set(rows.dropFirst().filter { $0.count >= 8 && $0[1] == "Service" && $0[5] == ServiceType.adBlue.rawValue }.map { $0[0] })

        for (index, row) in rows.dropFirst().enumerated() {
            if index % 20 == 0 { importProgress = Double(index) / totalRows; try? await Task.sleep(nanoseconds: 10_000_000) }
            guard row.count >= 8 else { continue }

            let vehicleName = row[0], recordType = row[1], dateStr = row[2], odoStr = row[3]
            let costStr = row[4], detailsStr = row[5], locStr = row[6], notesStr = row[7]

            // A `Vehicle` row only carries settings, handled above.
            guard recordType != "Vehicle" else { continue }

            let vehicle: Vehicle
            if let existing = existingVehicles.first(where: { $0.name == vehicleName }) {
                vehicle = existing
                // An earlier bare import left this vehicle at its defaults; complete it.
                if existing.isBareFromImport, let details = vehicleDetails.removeValue(forKey: vehicleName) { details.apply(to: existing); vehiclesCompleted += 1 }
            } else {
                let kinds = energyKinds[vehicleName] ?? (0, 0)
                if kinds.kWh > 0 && kinds.fuel == 0 {
                    vehicle = Vehicle(name: vehicleName, fuelType: .electric, fuelUnit: .kwh, efficiencyUnit: .miPerKWh)
                } else if kinds.kWh > 0 {
                    vehicle = Vehicle(name: vehicleName, fuelType: .plugInHybrid)
                } else if adBlueVehicles.contains(vehicleName) {
                    vehicle = Vehicle(name: vehicleName, fuelType: .diesel)
                    vehicle.usesAdBlue = true
                } else {
                    vehicle = Vehicle(name: vehicleName)
                }
                // The file's own details beat the guess above.
                if let details = vehicleDetails.removeValue(forKey: vehicleName) { details.apply(to: vehicle) }
                modelContext.insert(vehicle)
                existingVehicles.append(vehicle)
                modelContext.insert(Trip(name: "Since Day One - \(vehicleName)", startDate: .distantPast, endDate: .distantFuture, vehicle: vehicle), alongside: vehicle)
            }

            // Exports write "2026-12-09 14:30"; older ones used the device's own
            // short style, so that is tried for anything else.
            let isStandard = dateStr.wholeMatch(of: /\d{4}-\d{2}-\d{2}.*/) != nil
            let date = (isStandard ? parseFlexibleDate(dateStr) : nil) ?? dateFormatter.date(from: dateStr) ?? parseFlexibleDate(dateStr) ?? Date()
            let odo = Double(odoStr)
            let cost = Double(costStr) ?? 0
            // Latitude / Longitude are optional trailing columns (18, 19); files from
            // before they existed, and other apps' exports, have none.
            let latitude = row.count > 18 ? Double(row[18]) : nil
            let longitude = row.count > 19 ? Double(row[19]) : nil
            let hasValidCoordinates = latitude.map { abs($0) <= 90 } == true && longitude.map { abs($0) <= 180 } == true
            let placed: GasLocation? = locStr.isEmpty || !hasValidCoordinates ? nil : resolveLocation(name: locStr, latitude: latitude ?? 0, longitude: longitude ?? 0, cache: &existingLocations, modelContext: modelContext, vehicle: vehicle, unplaced: &unplacedLocations)
            /// The row's station; called only for a row that is new here, so a
            /// second import leaves no station without logs behind.
            func station() -> GasLocation? {
                placed ?? (locStr.isEmpty ? nil : resolveLocation(name: locStr, latitude: 0, longitude: 0, cache: &existingLocations, modelContext: modelContext, vehicle: vehicle, unplaced: &unplacedLocations, keepsUnplaced: hasPositions))
            }

            if recordType == "Fuel" {
                let components = detailsStr.components(separatedBy: " ")
                let vol = components.first.flatMap { Double($0) } ?? 0
                let unit = FuelUnit(rawValue: components.dropFirst().joined(separator: " ")) ?? .gallons
                let pricePerUnit = vol > 0 ? (cost / vol) : 0
                // Fuel Grade is an optional trailing column added later.
                let grade = row.count > 8 ? FuelGrade(rawValue: row[8]) : nil
                // EV charging details: optional trailing columns, empty for gas.
                let charger = row.count > 9 ? ChargerType(rawValue: row[9]) : nil
                let startSoC = row.count > 10 ? Double(row[10]) : nil
                let endSoC = row.count > 11 ? Double(row[11]) : nil
                let minutes = row.count > 12 ? Int(row[12]) : nil
                let fee = row.count > 13 ? Double(row[13]) : nil
                let planName = row.count > 14 && !row[14].isEmpty ? row[14] : nil
                let offPeak = row.count > 15 ? Double(row[15]) : nil
                // Exported Cost is the all-in total, so the energy price excludes any session fee.
                let energyPrice = vol > 0 ? max(0, cost - (fee ?? 0)) / vol : 0

                if !(vehicle.fillUps ?? []).contains(where: { !added.contains(ObjectIdentifier($0)) && abs($0.date.timeIntervalSince(date)) < 60 && $0.volume == vol }) {
                    // Files from before partial fills were exported leave the column empty.
                    let isFull = row.count <= 17 || row[17] != "0"
                    let fill = FillUp(date: date, odometer: odo, volume: vol, pricePerUnit: fee == nil ? pricePerUnit : energyPrice, isFullTank: isFull, notes: notesStr, unit: unit, grade: grade, vehicle: vehicle, location: station(), chargerType: charger, startSoC: startSoC, endSoC: endSoC, durationMinutes: minutes, sessionFee: fee, ratePlanName: planName, offPeakKWh: offPeak)
                    fill.missedPrevious = field(row, Self.missedPreviousColumn) == "1"
                    let gradeName = field(row, Self.gradeNameColumn)
                    if !gradeName.isEmpty { fill.customGradeLabel = gradeName }
                    modelContext.insert(fill, alongside: vehicle)
                    added.insert(ObjectIdentifier(fill))
                }
            } else if recordType == "Service" {
                let type = ServiceType(rawValue: detailsStr) ?? .general
                if !(vehicle.services ?? []).contains(where: { !added.contains(ObjectIdentifier($0)) && abs($0.date.timeIntervalSince(date)) < 60 && $0.type == type }) {
                    let fluidVolume = row.count > 16 ? Double(row[16]) : nil
                    let fullFlag: Bool? = row.count > 17 && !row[17].isEmpty ? row[17] == "1" : nil
                    let service = ServiceRecord(date: date, odometer: odo ?? 0, type: type, cost: cost, notes: notesStr, vehicle: vehicle, location: station(), volume: fluidVolume, filledToFull: fullFlag)
                    modelContext.insert(service, alongside: vehicle)
                    added.insert(ObjectIdentifier(service))
                }
            } else if recordType == "Expense" {
                let name = field(row, Self.expenseNameColumn)
                if !(vehicle.expenses ?? []).contains(where: { !added.contains(ObjectIdentifier($0)) && abs($0.date.timeIntervalSince(date)) < 60 && $0.categoryRaw == detailsStr && $0.name == name && $0.amount == cost }) {
                    let expense = VehicleExpense(date: date, amount: cost, category: .other, name: name, notes: notesStr, odometer: odo, repeats: ExpenseRepeat(rawValue: field(row, Self.repeatColumn)), repeatEndDate: parseFlexibleDate(field(row, Self.repeatEndColumn)), vehicle: vehicle)
                    // Raw, so a kind added by a later version survives the trip.
                    if !detailsStr.isEmpty { expense.categoryRaw = detailsStr }
                    modelContext.insert(expense, alongside: vehicle)
                    added.insert(ObjectIdentifier(expense))
                }
            } else {
                importDetailRow(recordType, field(row, Self.vehicleDetailsColumn), vehicle: vehicle, modelContext: modelContext)
            }
        }
        // Details left over belong to vehicles the log rows didn't reach: a vehicle with no
        // logs in the file is created, and an existing bare one is completed.
        for (name, details) in vehicleDetails {
            if let existing = existingVehicles.first(where: { $0.name == name }) {
                if existing.isBareFromImport { details.apply(to: existing); vehiclesCompleted += 1 }
            } else {
                let vehicle = Vehicle(name: name)
                details.apply(to: vehicle)
                modelContext.insert(vehicle)
                existingVehicles.append(vehicle)
                modelContext.insert(Trip(name: "Since Day One - \(name)", startDate: .distantPast, endDate: .distantFuture, vehicle: vehicle), alongside: vehicle)
            }
        }
        try? modelContext.save()
    }
    
    /// A trip, tire set or document, carried whole as JSON (see NativeCSVWriter).
    /// Matched by id, so importing the same file twice adds nothing.
    private func importDetailRow(_ recordType: String, _ json: String, vehicle: Vehicle, modelContext: NSManagedObjectContext) {
        switch recordType {
        case "Trip":
            guard let details = NativeCSVWriter.decode(TripCSVDetails.self, from: json),
                  !((try? modelContext.fetch(Trip.self)) ?? []).contains(where: { $0.id == details.id }) else { return }
            var category: TripCategory?
            if let name = details.category, !name.isEmpty {
                let all = (try? modelContext.fetch(TripCategory.self)) ?? []
                if let existing = FamilySharing.shared.compatibleCategories(for: vehicle, from: all).first(where: { $0.name == name }) {
                    category = existing
                } else {
                    let new = TripCategory(name: name)
                    modelContext.insert(new, alongside: vehicle)
                    category = new
                }
                // A rate already set here stays.
                if let category, category.mileageRate == nil {
                    category.mileageRate = details.mileageRate
                    category.mileageRateUnitRaw = details.mileageRateUnit
                }
            }
            modelContext.insert(Trip(id: details.id, name: details.name, startDate: details.startDate, endDate: details.endDate, startOdometer: details.startOdometer, endOdometer: details.endOdometer, category: category, vehicle: vehicle), alongside: vehicle)
        case "Tires":
            guard let details = NativeCSVWriter.decode(BackupTireSet.self, from: json),
                  !((try? modelContext.fetch(VehicleTireSet.self)) ?? []).contains(where: { $0.id == details.id }) else { return }
            modelContext.insert(details.makeTireSet(for: vehicle), alongside: vehicle)
        case "Document":
            guard let details = NativeCSVWriter.decode(BackupDocument.self, from: json),
                  !((try? modelContext.fetch(VehicleDocument.self)) ?? []).contains(where: { $0.id == details.id }) else { return }
            modelContext.insert(details.makeDocument(for: vehicle), alongside: vehicle)
        default:
            break
        }
    }

    /// Reuses an existing GasLocation by name/coordinates instead of
    /// inserting a fresh row per CSV line, matching how manual entry already
    /// dedupes (see AddFillUpView.resolveLocation) - every importer here used
    /// to insert unconditionally, which left duplicate "Test Station"-style
    /// rows that then showed up as literal duplicate entries in the app's
    /// location-suggestion lists.
    private func resolveLocation(name: String, latitude: Double, longitude: Double, cache: inout [GasLocation], modelContext: NSManagedObjectContext, vehicle: Vehicle) -> GasLocation {
        var unplaced: Set<ObjectIdentifier> = []
        return resolveLocation(name: name, latitude: latitude, longitude: longitude, cache: &cache, modelContext: modelContext, vehicle: vehicle, unplaced: &unplaced)
    }

    /// - Parameters:
    ///   - unplaced: stations this import made without a position. They never take
    ///     another row's position, unlike ones left by an earlier import.
    ///   - keepsUnplaced: match a row without a position only to such stations.
    private func resolveLocation(name: String, latitude: Double, longitude: Double, cache: inout [GasLocation], modelContext: NSManagedObjectContext, vehicle: Vehicle, unplaced: inout Set<ObjectIdentifier>, keepsUnplaced: Bool = false) -> GasLocation {
        let isPlaced = latitude != 0 || longitude != 0
        // Only stations in the vehicle's share zone; see FamilySharing.
        let candidates = FamilySharing.shared.compatibleLocations(for: vehicle, from: cache).filter {
            isPlaced ? !unplaced.contains(ObjectIdentifier($0)) : !(keepsUnplaced && $0.hasCoordinates)
        }
        if let existing = GasLocation.matching(name: name, latitude: latitude, longitude: longitude, in: candidates) {
            // A name-only record from an earlier import gains its position once a
            // file that has one comes along.
            if !existing.hasCoordinates, isPlaced {
                existing.latitude = latitude
                existing.longitude = longitude
            }
            return existing
        }
        let loc = GasLocation(name: name, latitude: latitude, longitude: longitude)
        modelContext.insert(loc, alongside: vehicle)
        cache.append(loc)
        if !isPlaced { unplaced.insert(ObjectIdentifier(loc)) }
        return loc
    }

    private func field(_ row: [String], _ index: Int?) -> String {
        guard let index, row.indices.contains(index) else { return "" }
        return row[index]
    }

    private func columnIndex(in header: [String], matching needles: [String]) -> Int? {
        header.firstIndex { col in
            let lower = col.lowercased()
            return needles.contains { lower.contains($0) }
        }
    }

    /// Parses a number out of a spreadsheet-style cell: "22,492", "$5.10",
    /// "11.430". Keeps digits, the decimal point and a minus sign, so
    /// thousands separators and currency symbols don't turn a value into nil.
    private func parseNumber(_ text: String) -> Double? {
        Double(text.filter { $0.isNumber || $0 == "." || $0 == "-" })
    }

    /// Handles both of Fuelly's export layouts: the older one
    /// (`car_name`, `fuelup_date`, litres/gallons, price...) and the current
    /// one (`Type, MPG, Date, Time, Vehicle, Odometer, Filled Up,
    /// Cost/Gallon, Gallons, Total Cost, ...`). The current one used to fall
    /// straight through the first guard below - no vehicle/date column
    /// matched - so nothing was imported, silently.
    private func importFuellyCSV(_ rows: [[String]], modelContext: NSManagedObjectContext) async {
        guard rows.count > 1 else { return }
        let header = rows[0].map { $0.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) }
        guard let vehicleCol = columnIndex(in: header, matching: ["car_name", "car name", "vehicle name"]) ?? header.firstIndex(of: "vehicle"),
              let dateCol = columnIndex(in: header, matching: ["fuelup_date", "fuelup date", "fuelup"]) ?? header.firstIndex(of: "date") else { return }
        let timeCol = header.firstIndex(of: "time")
        let odoCol = columnIndex(in: header, matching: ["odometer", "odo"])
        // Exact names first: a plain "contains gallon" match would pick the
        // "Cost/Gallon" column (which comes before "Gallons") as the volume.
        let volumeNames: Set<String> = ["gallons", "gallon", "liters", "litres", "liter", "litre"]
        let volCol = header.firstIndex(where: { volumeNames.contains($0) })
            ?? header.firstIndex(where: { ($0.contains("litre") || $0.contains("gallon")) && !$0.contains("cost") && !$0.contains("price") && !$0.contains("/") })
        let priceCol = header.firstIndex(where: { $0.hasPrefix("cost/") || $0.contains("price") })
        let totalCol = header.firstIndex(of: "total cost")
        let notesCol = columnIndex(in: header, matching: ["notes", "note"]) ?? columnIndex(in: header, matching: ["tags"])
        let partialCol = columnIndex(in: header, matching: ["partial"])
        let missedCol = columnIndex(in: header, matching: ["missed"])
        let filledUpCol = header.firstIndex(where: { $0 == "filled up" || $0 == "filled_up" })
        let latCol = columnIndex(in: header, matching: ["latitude"])
        let lonCol = columnIndex(in: header, matching: ["longitude", "long"])
        let brandCol = columnIndex(in: header, matching: ["brand", "station", "fueling station"])
        let unit: FuelUnit = header.contains(where: { $0.contains("gallon") }) ? .gallons : .liters
        guard let volCol else { return }

        let existingVehicles = (try? modelContext.fetch(Vehicle.self)) ?? []
        var vehiclesByName = Dictionary(existingVehicles.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        var existingLocations = (try? modelContext.fetch(GasLocation.self)) ?? []
        let total = Double(max(1, rows.count - 1))

        for (index, row) in rows.dropFirst().enumerated() {
            if index % 20 == 0 { importProgress = Double(index) / total; try? await Task.sleep(nanoseconds: 10_000_000) }
            let name = field(row, vehicleCol).trimmingCharacters(in: .whitespacesAndNewlines)
            let dateText = field(row, dateCol).trimmingCharacters(in: .whitespacesAndNewlines)
            let timeText = field(row, timeCol).trimmingCharacters(in: .whitespacesAndNewlines)
            // With a time column, "2024-04-19 10:57 AM" keeps same-day fill-ups
            // distinct; fall back to the bare date if the time won't parse.
            guard !name.isEmpty,
                  let date = (timeText.isEmpty ? nil : parseFlexibleDate("\(dateText) \(timeText)")) ?? parseFlexibleDate(dateText) else { continue }

            // Rows without fuel (Fuelly also exports service rows in this
            // file) are skipped before a vehicle is created for them.
            let vol = parseNumber(field(row, volCol)) ?? 0
            guard vol > 0 else { continue }

            let vehicle: Vehicle
            if let existing = vehiclesByName[name] {
                vehicle = existing
            } else {
                vehicle = Vehicle(name: name)
                modelContext.insert(vehicle)
                vehiclesByName[name] = vehicle
                modelContext.insert(Trip(name: "Since Day One - \(name)", startDate: .distantPast, endDate: .distantFuture, vehicle: vehicle), alongside: vehicle)
            }

            var price = parseNumber(field(row, priceCol)) ?? 0
            if price <= 0, let totalCost = parseNumber(field(row, totalCol)), totalCost > 0 { price = totalCost / vol }
            let odo = parseNumber(field(row, odoCol))
            let isFull: Bool
            if let filledUpCol {
                // Fuelly marks fill-ups Full, Partial or Reset; only Partial
                // isn't a full tank (Reset is a full tank after a missed fill).
                isFull = field(row, filledUpCol).lowercased() != "partial"
            } else {
                isFull = !(["1", "yes", "true"].contains(field(row, partialCol).lowercased()))
            }
            let notes = field(row, notesCol)
            let brandName = field(row, brandCol).trimmingCharacters(in: .whitespacesAndNewlines)
            var loc: GasLocation? = nil
            if !brandName.isEmpty {
                loc = resolveLocation(name: brandName, latitude: Double(field(row, latCol)) ?? 0, longitude: Double(field(row, lonCol)) ?? 0, cache: &existingLocations, modelContext: modelContext, vehicle: vehicle)
            }

            if !(vehicle.fillUps ?? []).contains(where: { abs($0.date.timeIntervalSince(date)) < 60 && $0.volume == vol }) {
                let fill = FillUp(date: date, odometer: odo, volume: vol, pricePerUnit: price, isFullTank: isFull, notes: notes, unit: unit, vehicle: vehicle, location: loc)
                fill.missedPrevious = field(row, filledUpCol).lowercased() == "reset" || ["1", "yes", "true"].contains(field(row, missedCol).lowercased())
                modelContext.insert(fill, alongside: vehicle)
            }
        }
        try? modelContext.save()
    }

    private func importFuelioCSV(_ rows: [[String]], modelContext: NSManagedObjectContext) async {
        let marker = { (row: [String]) -> String in (row.first ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        if rows.contains(where: { marker($0).hasPrefix("##") }) {
            await importFuelioSectionedCSV(rows, modelContext: modelContext)
        } else {
            await importFuelioFlatCSV(rows, modelContext: modelContext)
        }
    }

    private func importFuelioSectionedCSV(_ rows: [[String]], modelContext: NSManagedObjectContext) async {
        var vehicleName = "Imported Vehicle"
        var odometerUnit: OdometerUnit = .miles
        var fuelUnit: FuelUnit = .gallons
        var logHeader: [String] = []
        var logRows: [[String]] = []

        var i = 0
        while i < rows.count {
            let first = (rows[i].first ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if first.hasPrefix("##") {
                let section = first
                i += 1
                var sectionRows: [[String]] = []
                while i < rows.count {
                    let row = rows[i]
                    let rowFirst = (row.first ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    if rowFirst.hasPrefix("##") { break }
                    if !row.allSatisfy({ $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) { sectionRows.append(row) }
                    i += 1
                }
                if section.contains("Vehicle"), let headerRow = sectionRows.first, let dataRow = sectionRows.dropFirst().first(where: { !($0.first ?? "").isEmpty }) {
                    if let name = dataRow.first, !name.isEmpty { vehicleName = name.trimmingCharacters(in: .whitespacesAndNewlines) }
                    if let idx = headerRow.firstIndex(where: { $0.lowercased().contains("fuelunit") }), dataRow.indices.contains(idx) {
                        let fu = dataRow[idx].lowercased()
                        fuelUnit = (fu == "l" || fu.contains("liter") || fu.contains("litre")) ? .liters : .gallons
                    }
                    if let idx = headerRow.firstIndex(where: { $0.lowercased().contains("distunit") }), dataRow.indices.contains(idx) {
                        let du = dataRow[idx].lowercased()
                        odometerUnit = du.contains("km") ? .kilometers : .miles
                    }
                } else if section.contains("Log"), let headerRow = sectionRows.first {
                    logHeader = headerRow.map { $0.lowercased() }
                    logRows = Array(sectionRows.dropFirst())
                }
            } else {
                i += 1
            }
        }
        guard !logHeader.isEmpty else { return }

        let dateCol = columnIndex(in: logHeader, matching: ["data", "date"])
        let odoCol = columnIndex(in: logHeader, matching: ["odo"])
        let volCol = columnIndex(in: logHeader, matching: ["fuel"])
        let fullCol = columnIndex(in: logHeader, matching: ["full"])
        let missedCol = columnIndex(in: logHeader, matching: ["missed"])
        let priceCol = columnIndex(in: logHeader, matching: ["price"])
        let latCol = columnIndex(in: logHeader, matching: ["lat"])
        let lonCol = columnIndex(in: logHeader, matching: ["long"])
        let cityCol = columnIndex(in: logHeader, matching: ["city", "station"])
        let notesCol = columnIndex(in: logHeader, matching: ["note"])
        guard let dateCol, let volCol else { return }

        let existingVehicles = (try? modelContext.fetch(Vehicle.self)) ?? []
        let vehicle: Vehicle
        if let existing = existingVehicles.first(where: { $0.name == vehicleName }) {
            vehicle = existing
        } else {
            vehicle = Vehicle(name: vehicleName)
            vehicle.odometerUnit = odometerUnit
            vehicle.fuelUnit = fuelUnit
            modelContext.insert(vehicle)
            modelContext.insert(Trip(name: "Since Day One - \(vehicleName)", startDate: .distantPast, endDate: .distantFuture, vehicle: vehicle), alongside: vehicle)
        }

        var existingLocations = (try? modelContext.fetch(GasLocation.self)) ?? []
        let total = Double(max(1, logRows.count))
        for (index, row) in logRows.enumerated() {
            if index % 20 == 0 { importProgress = Double(index) / total; try? await Task.sleep(nanoseconds: 10_000_000) }
            guard let date = parseFlexibleDate(field(row, dateCol)) else { continue }
            let vol = Double(field(row, volCol)) ?? 0
            guard vol > 0 else { continue }
            let price = Double(field(row, priceCol)) ?? 0
            let pricePerUnit = price > vol ? price / vol : price
            let fullValue = field(row, fullCol).lowercased()
            let isFull = !(["0", "no", "false", "n", "partial"].contains(fullValue))
            let cityName = field(row, cityCol).trimmingCharacters(in: .whitespacesAndNewlines)
            var loc: GasLocation? = nil
            if !cityName.isEmpty {
                loc = resolveLocation(name: cityName, latitude: Double(field(row, latCol)) ?? 0, longitude: Double(field(row, lonCol)) ?? 0, cache: &existingLocations, modelContext: modelContext, vehicle: vehicle)
            }
            let notes = field(row, notesCol)
            if !(vehicle.fillUps ?? []).contains(where: { abs($0.date.timeIntervalSince(date)) < 60 && $0.volume == vol }) {
                let fill = FillUp(date: date, odometer: Double(field(row, odoCol)), volume: vol, pricePerUnit: pricePerUnit, isFullTank: isFull, notes: notes, unit: fuelUnit, vehicle: vehicle, location: loc)
                fill.missedPrevious = ["1", "yes", "true"].contains(field(row, missedCol).lowercased())
                modelContext.insert(fill, alongside: vehicle)
            }
        }
        try? modelContext.save()
    }

    private func importFuelioFlatCSV(_ rows: [[String]], modelContext: NSManagedObjectContext) async {
        guard rows.count > 1 else { return }
        let header = rows[0].map { $0.lowercased() }
        let dateCol = columnIndex(in: header, matching: ["date"])
        let odoCol = columnIndex(in: header, matching: ["odometer", "odo"])
        let volCol = columnIndex(in: header, matching: ["fuel_amount", "fuel", "litre", "gallon"])
        let totalPriceCol = columnIndex(in: header, matching: ["total_price", "total price", "total cost", "cost", "total"])
        let ppuCol = columnIndex(in: header, matching: ["price_per_liter", "price per liter", "price_per_litre", "price"])
        let stationCol = columnIndex(in: header, matching: ["station", "city"])
        let notesCol = columnIndex(in: header, matching: ["note"])
        guard let dateCol, let volCol else { return }
        let fuelUnit: FuelUnit = header.contains(where: { $0.contains("liter") || $0.contains("litre") }) ? .liters : .gallons

        let existingVehicles = (try? modelContext.fetch(Vehicle.self)) ?? []
        let vehicle: Vehicle
        if let existing = existingVehicles.first {
            vehicle = existing
        } else {
            vehicle = Vehicle(name: "Imported Vehicle")
            vehicle.fuelUnit = fuelUnit
            modelContext.insert(vehicle)
            modelContext.insert(Trip(name: "Since Day One - Imported Vehicle", startDate: .distantPast, endDate: .distantFuture, vehicle: vehicle), alongside: vehicle)
        }

        var existingLocations = (try? modelContext.fetch(GasLocation.self)) ?? []
        let total = Double(max(1, rows.count - 1))
        for (index, row) in rows.dropFirst().enumerated() {
            if index % 20 == 0 { importProgress = Double(index) / total; try? await Task.sleep(nanoseconds: 10_000_000) }
            guard let date = parseFlexibleDate(field(row, dateCol)) else { continue }
            let vol = Double(field(row, volCol)) ?? 0
            guard vol > 0 else { continue }
            let pricePerUnit: Double
            if let totalPriceCol, let totalPrice = Double(field(row, totalPriceCol)) {
                pricePerUnit = totalPrice / vol
            } else {
                pricePerUnit = Double(field(row, ppuCol)) ?? 0
            }
            let stationName = field(row, stationCol).trimmingCharacters(in: .whitespacesAndNewlines)
            var loc: GasLocation? = nil
            if !stationName.isEmpty {
                loc = resolveLocation(name: stationName, latitude: 0, longitude: 0, cache: &existingLocations, modelContext: modelContext, vehicle: vehicle)
            }
            let notes = field(row, notesCol)
            if !(vehicle.fillUps ?? []).contains(where: { abs($0.date.timeIntervalSince(date)) < 60 && $0.volume == vol }) {
                modelContext.insert(FillUp(date: date, odometer: Double(field(row, odoCol)), volume: vol, pricePerUnit: pricePerUnit, isFullTank: true, notes: notes, unit: fuelUnit, vehicle: vehicle, location: loc), alongside: vehicle)
            }
        }
        try? modelContext.save()
    }

    private func importMileIQCSV(_ rows: [[String]], modelContext: NSManagedObjectContext) async {
        guard rows.count > 1 else { return }
        let header = rows[0].map { $0.lowercased() }
        guard let startDateCol = columnIndex(in: header, matching: ["start date", "date"]),
              let distCol = columnIndex(in: header, matching: ["distance", "miles", "mileage"]) else { return }
        let startTimeCol = columnIndex(in: header, matching: ["start time", "time"])
        let endTimeCol = columnIndex(in: header, matching: ["end time"])
        let startLocCol = columnIndex(in: header, matching: ["start location", "start loc", "location"])
        let endLocCol = columnIndex(in: header, matching: ["end location", "end loc"])
        let classCol = columnIndex(in: header, matching: ["classification", "class"])
        let purposeCol = columnIndex(in: header, matching: ["purpose", "category"])
        let noteCol = columnIndex(in: header, matching: ["note", "description"])

        let existingVehicles = (try? modelContext.fetch(Vehicle.self)) ?? []
        let vehicle: Vehicle
        if let existing = existingVehicles.first {
            vehicle = existing
        } else {
            vehicle = Vehicle(name: "Imported Vehicle")
            modelContext.insert(vehicle)
            modelContext.insert(Trip(name: "Since Day One - Imported Vehicle", startDate: .distantPast, endDate: .distantFuture, vehicle: vehicle), alongside: vehicle)
        }

        let existingCategories = (try? modelContext.fetch(TripCategory.self)) ?? []
        var categoryMap = Dictionary(uniqueKeysWithValues: existingCategories.map { ($0.name, $0) })
        var allTrips = (try? modelContext.fetch(Trip.self)) ?? []

        let total = Double(max(1, rows.count - 1))
        for (index, row) in rows.dropFirst().enumerated() {
            if index % 20 == 0 { importProgress = Double(index) / total; try? await Task.sleep(nanoseconds: 10_000_000) }
            let dateStr = field(row, startDateCol)
            guard let startDate = parseFlexibleDate(dateStr) else { continue }

            var endDate = startDate
            let startTime = field(row, startTimeCol).trimmingCharacters(in: .whitespaces)
            let endTime = field(row, endTimeCol).trimmingCharacters(in: .whitespaces)
            if !startTime.isEmpty, let d = parseFlexibleDate("\(dateStr) \(startTime)") { endDate = d }
            if !endTime.isEmpty, let d = parseFlexibleDate("\(dateStr) \(endTime)") { endDate = d }

            let distance = Double(field(row, distCol)) ?? 0
            let purpose = field(row, purposeCol).trimmingCharacters(in: .whitespaces)
            let classification = field(row, classCol).trimmingCharacters(in: .whitespaces)
            let label = purpose.isEmpty ? (classification.isEmpty ? "MileIQ Drive" : classification) : purpose
            let startLoc = field(row, startLocCol).trimmingCharacters(in: .whitespaces)
            let endLoc = field(row, endLocCol).trimmingCharacters(in: .whitespaces)

            var notes = field(row, noteCol)
            if distance > 0 {
                let distanceText = String(format: "%.1f mi", distance)
                notes = notes.isEmpty ? distanceText : "\(notes)\nDistance: \(distanceText)"
            }
            if !startLoc.isEmpty || !endLoc.isEmpty {
                let route = "\(startLoc) to \(endLoc)"
                notes = notes.isEmpty ? route : "\(notes)\n\(route)"
            }

            let catName = purpose.isEmpty ? classification : purpose
            var category: TripCategory? = nil
            if !catName.isEmpty {
                if let existing = categoryMap[catName] { category = existing }
                else {
                    let newCat = TripCategory(name: catName)
                    modelContext.insert(newCat)
                    categoryMap[catName] = newCat
                    category = newCat
                }
            }

            if !allTrips.contains(where: { $0.name == label && abs($0.startDate.timeIntervalSince(startDate)) < 86400 }) {
                let trip = Trip(name: label, startDate: startDate, endDate: endDate, category: category, vehicle: vehicle)
                modelContext.insert(trip)
                allTrips.append(trip)
            }
        }
        try? modelContext.save()
    }

    private func importRoadTripCSV(_ rows: [[String]], modelContext: NSManagedObjectContext) async {
        var vehicleName = "Imported Vehicle"
        for (i, row) in rows.enumerated() {
            if row.first == "VEHICLE" && i + 2 < rows.count { vehicleName = rows[i+2].first ?? "Imported Vehicle"; break }
        }
        
        var existingVehicles = (try? modelContext.fetch(Vehicle.self)) ?? []
        let vehicle: Vehicle
        if let existing = existingVehicles.first(where: { $0.name == vehicleName }) {
            vehicle = existing
        } else {
            vehicle = Vehicle(name: vehicleName)
            modelContext.insert(vehicle)
            existingVehicles.append(vehicle)
            modelContext.insert(Trip(name: "Since Day One - \(vehicleName)", startDate: .distantPast, endDate: .distantFuture, vehicle: vehicle), alongside: vehicle)
        }
        
        var currentSection = ""
        let existingCategories = (try? modelContext.fetch(TripCategory.self)) ?? []
        var categoryMap = Dictionary(uniqueKeysWithValues: existingCategories.map { ($0.name, $0) })
        var existingLocations = (try? modelContext.fetch(GasLocation.self)) ?? []

        let totalRows = Double(rows.count)
        
        for i in 0..<rows.count {
            if i % 20 == 0 { importProgress = Double(i) / totalRows; try? await Task.sleep(nanoseconds: 10_000_000) }
            
            let row = rows[i]
            guard !row.isEmpty else { continue }
            
            let first = row[0].trimmingCharacters(in: .whitespacesAndNewlines)
            if ["FUEL RECORDS", "MAINTENANCE RECORDS", "ROAD TRIPS", "VEHICLE", "TIRE LOG", "VALUATIONS"].contains(first) {
                if first == "FUEL RECORDS" { currentSection = "FUEL" }
                else if first == "MAINTENANCE RECORDS" { currentSection = "MAINT" }
                else if first == "ROAD TRIPS" { currentSection = "TRIPS" }
                else { currentSection = "OTHER" }
                continue
            }
            if ["Odometer (mi)", "Description", "Name"].contains(first) { continue }
            
            if currentSection == "FUEL", row.count >= 7 {
                guard !first.lowercased().hasPrefix("odometer") else { continue }
                let vol = Double(row[3]) ?? 0
                let date = parseFlexibleDate(row[2]) ?? Date()
                let locStr = row.count > 9 ? row[9] : ""
                let loc: GasLocation? = locStr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : resolveLocation(name: locStr, latitude: Double(row.count > 10 ? row[10] : "") ?? 0, longitude: Double(row.count > 11 ? row[11] : "") ?? 0, cache: &existingLocations, modelContext: modelContext, vehicle: vehicle)

                if !(vehicle.fillUps ?? []).contains(where: { abs($0.date.timeIntervalSince(date)) < 60 && $0.volume == vol }) {
                    modelContext.insert(FillUp(date: date, odometer: Double(row[0]), volume: vol, pricePerUnit: Double(row[5]) ?? 0, isFullTank: (row.count > 7 ? row[7] : "") != "1", notes: row.count > 8 ? row[8] : "", unit: vehicle.fuelUnit, vehicle: vehicle, location: loc), alongside: vehicle)
                }
            } else if currentSection == "MAINT", row.count >= 6 {
                let cost = Double(row[3]) ?? 0
                let date = parseFlexibleDate(row[1]) ?? Date()
                let locStr = row[5]
                let loc: GasLocation? = locStr.isEmpty ? nil : resolveLocation(name: locStr, latitude: Double(row.count > 15 ? row[15] : "") ?? 0, longitude: Double(row.count > 16 ? row[16] : "") ?? 0, cache: &existingLocations, modelContext: modelContext, vehicle: vehicle)
                
                let lowerDesc = row[0].lowercased()
                let type: ServiceType
                if lowerDesc.contains("oil") {
                    type = .oilChange
                } else if lowerDesc.contains("tire") || lowerDesc.contains("rotation") {
                    type = .tires
                } else if lowerDesc.contains("brake") {
                    type = .brakes
                } else if lowerDesc.contains("battery") {
                    type = .battery
                } else {
                    type = .general
                }
                
                let finalNote = row[4].isEmpty ? row[0] : "\(row[0]) - \(row[4])"
                
                if !(vehicle.services ?? []).contains(where: { abs($0.date.timeIntervalSince(date)) < 60 && $0.type == type && $0.cost == cost }) {
                    modelContext.insert(ServiceRecord(date: date, odometer: Double(row[2]) ?? 0, type: type, cost: cost, notes: finalNote, vehicle: vehicle, location: loc), alongside: vehicle)
                }
            } else if currentSection == "TRIPS", row.count >= 5 {
                let startDate = parseFlexibleDate(row[1]) ?? Date()
                let catName = row.count > 9 ? row[9] : ""
                var category: TripCategory? = nil
                
                if !catName.isEmpty {
                    if let existing = categoryMap[catName] { category = existing } else {
                        let newCat = TripCategory(name: catName)
                        modelContext.insert(newCat); categoryMap[catName] = newCat; category = newCat
                    }
                }
                
                let allTrips = (try? modelContext.fetch(Trip.self)) ?? []
                if !allTrips.contains(where: { $0.name == row[0] && abs($0.startDate.timeIntervalSince(startDate)) < 86400 }) {
                    modelContext.insert(Trip(name: row[0], startDate: startDate, endDate: parseFlexibleDate(row[3]) ?? startDate, startOdometer: Double(row[2]), endOdometer: Double(row[4]), category: category, vehicle: vehicle), alongside: vehicle)
                }
            }
        }
        try? modelContext.save()
    }
    
    private func parseCSV(_ data: String) -> [[String]] {
        var result: [[String]] = [], currentRow: [String] = [], currentField = "", insideQuotes = false
        let characters = Array(data)
        var i = 0
        
        while i < characters.count {
            let char = characters[i]
            if char == "\"" {
                if insideQuotes, i + 1 < characters.count, characters[i + 1] == "\"" { currentField.append("\""); i += 1 } else { insideQuotes.toggle() }
            } else if char == ",", !insideQuotes {
                currentRow.append(currentField); currentField = ""
            } else if (char == "\n" || char == "\r" || char == "\r\n"), !insideQuotes {
                // "\r\n" is a single Character in Swift (one grapheme cluster),
                // so a Windows/Excel-style CSV never matched "\n" or "\r"
                // alone and the whole file parsed as one row - nothing imported.
                if char == "\r", i + 1 < characters.count, characters[i + 1] == "\n" { i += 1 }
                currentRow.append(currentField); result.append(currentRow); currentRow = []; currentField = ""
            } else { currentField.append(char) }
            i += 1
        }
        if !currentRow.isEmpty || !currentField.isEmpty { currentRow.append(currentField); result.append(currentRow) }
        return result
    }
}
