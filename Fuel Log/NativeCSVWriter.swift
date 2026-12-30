import Foundation
import FuelLogShared

/// A trip as carried in the app's own CSV. Its category travels by name, with
/// the mileage rate, so the trip is worth the same after an import.
struct TripCSVDetails: Codable {
    var id: UUID
    var name: String
    var startDate: Date
    var endDate: Date
    var startOdometer: Double?
    var endOdometer: Double?
    var category: String?
    var mileageRate: Double?
    var mileageRateUnit: String?

    init(trip: Trip) {
        id = trip.id; name = trip.name; startDate = trip.startDate; endDate = trip.endDate
        startOdometer = trip.startOdometer; endOdometer = trip.endOdometer
        category = trip.category?.name
        mileageRate = trip.category?.mileageRate; mileageRateUnit = trip.category?.mileageRateUnitRaw
    }
}

extension Trip {
    /// The open-ended "Since Day One" trip every vehicle starts with: it covers
    /// the whole log and was never driven, so exports and reports leave it out.
    var isWholeLog: Bool { startDate == .distantPast && endDate == .distantFuture }
}

/// Writes the app's own CSV, read back by `CSVImporter.importNativeCSV`.
///
/// Left out on purpose: photos, receipts and PDFs (they would swamp a text
/// file; the full backup carries them) and trips that belong to no vehicle.
@MainActor
enum NativeCSVWriter {
    /// New columns go at the end, so older versions still read the file.
    static let header = "Vehicle,Record Type,Date,Odometer,Cost,Details,Location,Notes,Fuel Grade,Charger Type,Start %,End %,Minutes,Session Fee,Rate Plan,Off-Peak kWh,Fluid Volume,Filled To Full,Latitude,Longitude,Vehicle Details,Missed Previous,Expense Name,Repeats,Repeats Until,Grade Name\n"

    /// One fixed form: the device's short style read back wrongly in another
    /// region (day and month swapped, or another calendar's year).
    static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter
    }()

    static func csv(for vehicles: [Vehicle]) -> String {
        header + vehicles.map(rows(for:)).joined()
    }

    /// The vehicle's own settings, then everything logged for it, oldest first.
    static func rows(for vehicle: Vehicle) -> String {
        var result = line(vehicle, "Vehicle") { $0[CSVImporter.vehicleDetailsColumn] = VehicleCSVDetails(vehicle: vehicle).csvField }
        for fill in (vehicle.fillUps ?? []).sorted(by: FillUp.isEarlier) {
            result += line(vehicle, "Fuel") { fields in
                fields[2] = dateFormatter.string(from: fill.date)
                fields[3] = fill.odometer?.odometerString ?? ""
                fields[4] = String(fill.totalCost)
                fields[5] = "\(fill.volume) \(fill.unit.rawValue)"
                fields[7] = fill.notes
                fields[8] = fill.gradeRaw ?? ""
                fields[9] = fill.chargerTypeRaw ?? ""
                fields[10] = fill.startSoC.map { String($0) } ?? ""
                fields[11] = fill.endSoC.map { String($0) } ?? ""
                fields[12] = fill.durationMinutes.map { String($0) } ?? ""
                fields[13] = fill.sessionFee.map { String($0) } ?? ""
                fields[14] = fill.ratePlanName ?? ""
                fields[15] = fill.offPeakKWh.map { String($0) } ?? ""
                fields[17] = fill.isFullTank ? "1" : "0"
                fields[CSVImporter.missedPreviousColumn] = fill.missedPrevious ? "1" : ""
                fields[CSVImporter.gradeNameColumn] = fill.customGradeLabel ?? ""
                setLocation(fill.location, in: &fields)
            }
        }
        for service in (vehicle.services ?? []).sorted(by: { $0.date < $1.date }) {
            result += line(vehicle, "Service") { fields in
                fields[2] = dateFormatter.string(from: service.date)
                fields[3] = service.odometer.odometerString
                fields[4] = String(service.cost)
                fields[5] = service.typeRaw
                fields[7] = service.notes
                fields[16] = service.volume.map { String($0) } ?? ""
                fields[17] = service.filledToFull.map { $0 ? "1" : "0" } ?? ""
                setLocation(service.location, in: &fields)
            }
        }
        for expense in (vehicle.expenses ?? []).sorted(by: { $0.date < $1.date }) {
            result += CSVImporter.exportRow(for: expense, vehicleName: vehicle.name, dateFormatter: dateFormatter)
        }
        // These have details with no column of their own, so each row shows the
        // main ones and carries the whole record as JSON, like a `Vehicle` row.
        for trip in (vehicle.trips ?? []).filter({ !$0.isWholeLog }).sorted(by: { $0.startDate < $1.startDate }) {
            result += line(vehicle, "Trip") { fields in
                fields[2] = dateFormatter.string(from: trip.startDate)
                fields[3] = trip.startOdometer?.odometerString ?? ""
                fields[5] = trip.category?.name ?? ""
                fields[CSVImporter.expenseNameColumn] = trip.name
                fields[CSVImporter.vehicleDetailsColumn] = json(TripCSVDetails(trip: trip))
            }
        }
        for tires in (vehicle.tireSets ?? []).sorted(by: { $0.title < $1.title }) {
            result += line(vehicle, "Tires") { fields in
                fields[2] = tires.purchaseDate.map { dateFormatter.string(from: $0) } ?? ""
                fields[5] = tires.kindRaw
                fields[7] = tires.notes
                fields[CSVImporter.expenseNameColumn] = tires.name
                fields[CSVImporter.vehicleDetailsColumn] = json(BackupTireSet(tires))
            }
        }
        for document in vehicle.documentsByExpiry {
            result += line(vehicle, "Document") { fields in
                fields[2] = dateFormatter.string(from: document.expiryDate)
                fields[5] = document.kindRaw
                fields[7] = document.notes
                fields[CSVImporter.expenseNameColumn] = document.name
                fields[CSVImporter.vehicleDetailsColumn] = json(BackupDocument(document, includesFiles: false))
            }
        }
        return result
    }

    private static func line(_ vehicle: Vehicle, _ recordType: String, fill: (inout [String]) -> Void) -> String {
        var fields = Array(repeating: "", count: CSVImporter.gradeNameColumn + 1)
        fields[0] = vehicle.name
        fields[1] = recordType
        fill(&fields)
        return CSVImporter.line(fields)
    }

    /// The name alone gave every imported stop no position, and an empty map.
    private static func setLocation(_ location: GasLocation?, in fields: inout [String]) {
        guard let location else { return }
        fields[6] = location.name
        guard location.hasCoordinates else { return }
        fields[18] = String(format: "%.6f", location.latitude)
        fields[19] = String(format: "%.6f", location.longitude)
    }

    private static func json(_ value: some Encodable) -> String {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return (try? String(data: encoder.encode(value), encoding: .utf8)) ?? ""
    }

    static func decode<Value: Decodable>(_ type: Value.Type, from field: String) -> Value? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(type, from: Data(field.utf8))
    }
}
