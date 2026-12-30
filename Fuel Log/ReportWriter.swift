import UIKit
import FuelLogShared

struct TaxRecord {
    let date: Date
    let kind: String
    let category: String
    let description: String
    var startOdometer = ""
    var endOdometer = ""
    var distance: Double? = nil
    let distanceUnit: OdometerUnit
    var cost: Double = 0
    let currencyCode: String
    let notes: String
    let vehicleName: String
    /// Localized description for the PDF only; the CSV keeps `description`.
    var pdfDescription: String? = nil
    /// A trip's distance at its category's mileage rate. Kept apart from
    /// `cost`: it is a deduction or a reimbursement, not money spent.
    var mileageValue: Double? = nil
}

struct ServiceReportRecord {
    let date: Date
    let type: String
    let odometer: String
    let odometerUnit: OdometerUnit
    let cost: Double
    let currencyCode: String
    let location: String
    let notes: String
    let vehicleName: String
    /// Localized type for the PDF only; the CSV keeps `type`.
    var pdfType: String? = nil
}

/// Builds the tax and service reports. Every record keeps its own vehicle's
/// currency and distance unit, so a garage with both dollars and euros, or
/// miles and kilometres, is never added into one meaningless figure.
@MainActor
enum ReportWriter {
    // MARK: Records

    /// - Parameter looseTrips: trips that belong to no vehicle, for a report on
    ///   all of them.
    static func taxRecords(for vehicles: [Vehicle], looseTrips: [Trip] = [], including isIncluded: (Date) -> Bool) -> [TaxRecord] {
        var records: [TaxRecord] = []
        for vehicle in vehicles {
            let unit = vehicle.odometerUnit, currency = vehicle.currencyRaw
            for fill in vehicle.fillUps ?? [] where isIncluded(fill.date) {
                records.append(TaxRecord(
                    date: fill.date, kind: "Expense", category: "Fuel", description: fill.location?.name ?? "Fuel Station",
                    endOdometer: fill.odometer?.odometerString ?? "", distanceUnit: unit,
                    cost: fill.totalCost, currencyCode: currency, notes: fill.notes, vehicleName: vehicle.name,
                    pdfDescription: fill.location?.name ?? String(localized: "Fuel Station")
                ))
            }
            for service in vehicle.services ?? [] where isIncluded(service.date) {
                records.append(TaxRecord(
                    date: service.date, kind: "Expense", category: "Maintenance", description: service.type.rawValue,
                    endOdometer: service.odometer > 0 ? service.odometer.odometerString : "", distanceUnit: unit,
                    cost: service.cost, currencyCode: currency, notes: service.notes, vehicleName: vehicle.name,
                    pdfDescription: service.type.displayName
                ))
            }
            for expense in vehicle.expenses ?? [] {
                // A repeating cost is one entry; the report lists each payment.
                // Its odometer reading was taken at the first one.
                for date in expense.paymentDates() where isIncluded(date) {
                    records.append(TaxRecord(
                        date: date, kind: "Expense", category: expense.category.rawValue,
                        description: expense.name.isEmpty ? expense.category.rawValue : expense.name,
                        endOdometer: date == expense.date ? expense.odometer?.odometerString ?? "" : "", distanceUnit: unit,
                        cost: expense.amount, currencyCode: currency, notes: expense.notes, vehicleName: vehicle.name,
                        pdfDescription: expense.title
                    ))
                }
            }
            for trip in vehicle.trips ?? [] where !trip.isWholeLog && isIncluded(trip.startDate) {
                records.append(record(for: trip, unit: unit, currency: currency))
            }
        }
        for trip in looseTrips where !trip.isWholeLog && isIncluded(trip.startDate) {
            records.append(record(for: trip, unit: trip.category?.mileageRateUnit ?? vehicles.first?.odometerUnit ?? .miles, currency: vehicles.first?.currencyRaw ?? "USD"))
        }
        return records.sorted { $0.date < $1.date }
    }

    private static func record(for trip: Trip, unit: OdometerUnit, currency: String) -> TaxRecord {
        TaxRecord(
            date: trip.startDate, kind: "Trip", category: trip.category?.name ?? "Uncategorized", description: trip.name,
            startOdometer: trip.startOdometer?.odometerString ?? "", endOdometer: trip.endOdometer?.odometerString ?? "",
            distance: trip.distance, distanceUnit: unit, currencyCode: currency, notes: trip.name,
            vehicleName: trip.vehicle?.name ?? "", mileageValue: trip.mileageValue
        )
    }

    static func serviceRecords(for vehicles: [Vehicle], including isIncluded: (Date) -> Bool) -> [ServiceReportRecord] {
        vehicles.flatMap { vehicle in
            (vehicle.services ?? []).filter { isIncluded($0.date) }.map { service in
                ServiceReportRecord(
                    date: service.date, type: service.type.rawValue,
                    odometer: service.odometer > 0 ? service.odometer.odometerString : "", odometerUnit: vehicle.odometerUnit,
                    cost: service.cost, currencyCode: vehicle.currencyRaw, location: service.location?.name ?? "",
                    notes: service.notes, vehicleName: vehicle.name, pdfType: service.type.displayName
                )
            }
        }
        .sorted { $0.date < $1.date }
    }

    // MARK: CSV

    /// The same in every region, and what every spreadsheet reads as a date.
    private static let csvDate: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private static func csvMoney(_ amount: Double) -> String {
        amount == 0 ? "" : String(format: "%.2f", amount)
    }

    /// To a tenth, so 45330.1 - 45210 isn't written as 120.09999999999854.
    private static func distanceText(_ distance: Double) -> String {
        ((distance * 10).rounded() / 10).odometerString
    }

    static func taxCSV(_ records: [TaxRecord]) -> String {
        "Date,Type,Vehicle,Category,Description,Start Odometer,End Odometer,Distance,Cost,Notes,Mileage Value,Currency,Distance Unit\n"
            + records.map { record in
                CSVImporter.line([
                    csvDate.string(from: record.date), record.kind, record.vehicleName, record.category, record.description,
                    record.startOdometer, record.endOdometer, record.distance.map(distanceText) ?? "", csvMoney(record.cost),
                    record.notes, record.mileageValue.map { String(format: "%.2f", $0) } ?? "", record.currencyCode, record.distanceUnit.rawValue,
                ])
            }.joined()
    }

    static func serviceCSV(_ records: [ServiceReportRecord]) -> String {
        "Date,Type,Vehicle,Location,Odometer,Cost,Notes,Currency,Odometer Unit\n"
            + records.map { record in
                CSVImporter.line([
                    csvDate.string(from: record.date), record.type, record.vehicleName, record.location, record.odometer,
                    csvMoney(record.cost), record.notes, record.currencyCode, record.odometerUnit.rawValue,
                ])
            }.joined()
    }

    // MARK: Totals

    private static func money(_ amount: Double, _ currencyCode: String) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = currencyCode
        formatter.maximumFractionDigits = 2
        return formatter.string(from: NSNumber(value: amount)) ?? "\(amount)"
    }

    /// "$310.00", or "$310.00 + €45.00" when the vehicles use both.
    static func totalText(_ amounts: [(amount: Double, currencyCode: String)], fallback: String) -> String {
        let totals = Dictionary(grouping: amounts, by: \.currencyCode).mapValues { $0.reduce(0) { $0 + $1.amount } }
        let spent = totals.filter { $0.value != 0 }.sorted { $0.key < $1.key }
        guard !spent.isEmpty else { return money(0, totals.count == 1 ? totals.keys.first ?? fallback : fallback) }
        return spent.map { money($0.value, $0.key) }.joined(separator: " + ")
    }

    // MARK: PDF

    /// One column of a report's table.
    private struct Column {
        let title: String
        let x: CGFloat
        let width: CGFloat
        var isNumber = false
    }

    private static let pageRect = CGRect(x: 0, y: 0, width: 612, height: 792)

    /// A title block, then a table over as many pages as it needs.
    private static func pdf(title: String, subtitle: String, summary: [(text: String, isBold: Bool)], columns: [Column], rows: [[String]]) -> Data {
        let today = Date().formatted(date: .numeric, time: .omitted)
        let titleFont = UIFont.boldSystemFont(ofSize: 18), sectionFont = UIFont.boldSystemFont(ofSize: 12)
        let bodyFont = UIFont.systemFont(ofSize: 10)
        return UIGraphicsPDFRenderer(bounds: pageRect).pdfData { context in
            context.beginPage()
            var y: CGFloat = 40

            func drawLine(_ text: String, font: UIFont, advance: CGFloat) {
                (text as NSString).draw(at: CGPoint(x: 40, y: y), withAttributes: [.font: font])
                y += advance
            }
            func drawRow(_ cells: [String], font: UIFont) {
                for (column, text) in zip(columns, cells) {
                    let style = NSMutableParagraphStyle()
                    style.lineBreakMode = .byTruncatingTail
                    style.alignment = column.isNumber ? .right : .left
                    (text as NSString).draw(in: CGRect(x: column.x, y: y, width: column.width, height: 14), withAttributes: [.font: font, .paragraphStyle: style])
                }
            }
            func drawHeader() {
                drawRow(columns.map(\.title), font: .boldSystemFont(ofSize: 9))
                y += 16
                context.cgContext.setStrokeColor(UIColor.systemGray4.cgColor)
                context.cgContext.setLineWidth(0.5)
                context.cgContext.move(to: CGPoint(x: 40, y: y - 3))
                context.cgContext.addLine(to: CGPoint(x: 572, y: y - 3))
                context.cgContext.strokePath()
            }

            drawLine(title, font: titleFont, advance: 26)
            drawLine(subtitle, font: bodyFont, advance: 16)
            drawLine(String(localized: "Generated: \(today)"), font: bodyFont, advance: 14)
            for line in summary { drawLine(line.text, font: line.isBold ? sectionFont : bodyFont, advance: 16) }
            y += 12
            drawHeader()
            for row in rows {
                if y > 750 {
                    context.beginPage()
                    y = 40
                    drawHeader()
                }
                drawRow(row, font: .systemFont(ofSize: 9))
                y += 14
            }
        }
    }

    static func taxPDF(_ records: [TaxRecord], vehicleLabel: String, timeframeLabel: String, currencyCode: String, distanceUnit: OdometerUnit) -> Data {
        var distances = Dictionary(grouping: records.filter { $0.distance != nil }, by: \.distanceUnit)
            .mapValues { $0.reduce(0) { $0 + ($1.distance ?? 0) } }
        if distances.isEmpty { distances[distanceUnit] = 0 }
        let units = distances.keys.sorted { $0 == distanceUnit || ($1 != distanceUnit && $0.rawValue < $1.rawValue) }
        // "500 Miles + 120 Kilometers": the first amount fills the sentence's
        // number, the rest follow its unit.
        let firstDistance = Int((distances[units[0]] ?? 0).rounded())
        let unitText = ([units[0].displayName] + units.dropFirst().map { "\(Int((distances[$0] ?? 0).rounded())) \($0.displayName)" }).joined(separator: " + ")

        let expenses = totalText(records.filter { $0.kind == "Expense" }.map { ($0.cost, $0.currencyCode) }, fallback: currencyCode)
        var summary = [
            (text: String(localized: "Total Expenses: \(expenses)"), isBold: true),
            (text: String(localized: "Total Distance: \(firstDistance) \(unitText) • \(records.count) records"), isBold: false),
        ]
        // What the trips are worth, per category, so each figure can go on its
        // own line of a return or a claim.
        let claims = Dictionary(grouping: records.filter { $0.mileageValue != nil }, by: \.category)
        for (category, trips) in claims.sorted(by: { $0.key < $1.key }) {
            let worth = totalText(trips.map { ($0.mileageValue ?? 0, $0.currencyCode) }, fallback: currencyCode)
            summary.append((text: String(localized: "Mileage Value, \(category): \(worth)"), isBold: true))
        }

        func kindText(_ kind: String) -> String {
            switch kind {
            case "Expense": return String(localized: "Expense")
            case "Trip": return String(localized: "Trip")
            default: return kind
            }
        }
        func categoryText(_ record: TaxRecord) -> String {
            switch record.category {
            case "Fuel": return String(localized: "Fuel")
            case "Maintenance": return String(localized: "Maintenance")
            case "Uncategorized": return String(localized: "Uncategorized")
            default: return (record.kind == "Expense" ? ExpenseCategory(rawValue: record.category)?.displayName : nil) ?? record.category
            }
        }
        return pdf(
            title: String(localized: "Fuel Log Tax Report"),
            subtitle: "\(vehicleLabel) • \(timeframeLabel)",
            summary: summary,
            columns: [
                Column(title: String(localized: "Date"), x: 40, width: 58),
                Column(title: String(localized: "Type"), x: 102, width: 46),
                Column(title: String(localized: "Category"), x: 152, width: 84),
                Column(title: String(localized: "Description"), x: 240, width: 130),
                Column(title: String(localized: "Odometer"), x: 374, width: 58, isNumber: true),
                Column(title: String(localized: "Distance"), x: 436, width: 52, isNumber: true),
                Column(title: String(localized: "Cost"), x: 492, width: 80, isNumber: true),
            ],
            rows: records.map { record in
                [
                    record.date.formatted(date: .numeric, time: .omitted), kindText(record.kind), categoryText(record),
                    record.pdfDescription ?? record.description,
                    record.endOdometer.isEmpty ? record.startOdometer : record.endOdometer,
                    record.distance.map(distanceText) ?? "",
                    record.cost == 0 ? "" : money(record.cost, record.currencyCode),
                ]
            }
        )
    }

    static func servicePDF(_ records: [ServiceReportRecord], vehicleLabel: String, timeframeLabel: String, currencyCode: String) -> Data {
        let total = totalText(records.map { ($0.cost, $0.currencyCode) }, fallback: currencyCode)
        return pdf(
            title: String(localized: "Fuel Log Service Report"),
            subtitle: "\(vehicleLabel) • \(timeframeLabel)",
            summary: [
                (text: String(localized: "Total Service Cost: \(total)"), isBold: true),
                (text: String(localized: "\(records.count) service records"), isBold: false),
            ],
            columns: [
                Column(title: String(localized: "Date"), x: 40, width: 66),
                Column(title: String(localized: "Type"), x: 110, width: 120),
                Column(title: String(localized: "Location"), x: 234, width: 170),
                Column(title: String(localized: "Odometer"), x: 408, width: 70, isNumber: true),
                Column(title: String(localized: "Cost"), x: 482, width: 90, isNumber: true),
            ],
            rows: records.map { record in
                [
                    record.date.formatted(date: .numeric, time: .omitted), record.pdfType ?? record.type, record.location,
                    record.odometer, record.cost == 0 ? "" : money(record.cost, record.currencyCode),
                ]
            }
        )
    }
}
