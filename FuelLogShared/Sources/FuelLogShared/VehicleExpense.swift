import Foundation
import CoreData

// MARK: - Kinds

/// What an expense was for. Raw values are stored: add cases, never rename.
public enum ExpenseCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case insurance = "Insurance"
    case finance = "Loan or Lease"
    case registration = "Registration"
    case parking = "Parking"
    case tolls = "Tolls"
    case carWash = "Car Wash"
    case accessories = "Accessories"
    case fine = "Fine"
    case roadside = "Roadside Assistance"
    case other = "Other"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .insurance: return String(localized: "Insurance", bundle: sharedLocalizationBundle)
        case .finance: return String(localized: "Loan or Lease", bundle: sharedLocalizationBundle)
        case .registration: return String(localized: "Registration", bundle: sharedLocalizationBundle)
        case .parking: return String(localized: "Parking", bundle: sharedLocalizationBundle)
        case .tolls: return String(localized: "Tolls", bundle: sharedLocalizationBundle)
        case .carWash: return String(localized: "Car Wash", bundle: sharedLocalizationBundle)
        case .accessories: return String(localized: "Accessories", bundle: sharedLocalizationBundle)
        case .fine: return String(localized: "Fine", bundle: sharedLocalizationBundle)
        case .roadside: return String(localized: "Roadside Assistance", bundle: sharedLocalizationBundle)
        case .other: return String(localized: "Other", bundle: sharedLocalizationBundle)
        }
    }

    public var icon: String {
        switch self {
        case .insurance: return "shield.fill"
        case .finance: return "building.columns.fill"
        case .registration: return "doc.text.fill"
        case .parking: return "parkingsign.circle.fill"
        case .tolls: return "road.lanes"
        case .carWash: return "bubbles.and.sparkles.fill"
        case .accessories: return "bag.fill"
        case .fine: return "exclamationmark.octagon.fill"
        case .roadside: return "phone.fill"
        case .other: return "creditcard.fill"
        }
    }
}

/// How often a cost comes back. Raw values are stored: add cases, never rename.
public enum ExpenseRepeat: String, Codable, CaseIterable, Identifiable, Sendable {
    case monthly = "Monthly"
    case quarterly = "Quarterly"
    case halfYearly = "Half-Yearly"
    case yearly = "Yearly"

    public var id: String { rawValue }

    public var months: Int {
        switch self {
        case .monthly: return 1
        case .quarterly: return 3
        case .halfYearly: return 6
        case .yearly: return 12
        }
    }

    public var displayName: String {
        switch self {
        case .monthly: return String(localized: "Every Month", bundle: sharedLocalizationBundle)
        case .quarterly: return String(localized: "Every 3 Months", bundle: sharedLocalizationBundle)
        case .halfYearly: return String(localized: "Every 6 Months", bundle: sharedLocalizationBundle)
        case .yearly: return String(localized: "Every Year", bundle: sharedLocalizationBundle)
        }
    }
}

// MARK: - VehicleExpense

/// A running cost that is neither fuel nor a service: parking, a toll,
/// insurance, a lease.
///
/// A repeating cost is one record. The payments are worked out from its start
/// date (see `paymentDates`) rather than written out as records each month:
/// two devices, or two people sharing a car, would each write their own.
public class VehicleExpense: NSManagedObject {
    public var id: UUID {
        get { uuidValue(forKey: "id") }
        set { setValue(newValue, forKey: "id") }
    }
    /// When it was paid; for a repeating cost, the first payment.
    public var date: Date {
        get { dateValue(forKey: "date") }
        set { setValue(newValue, forKey: "date") }
    }
    /// One payment, in the vehicle's currency.
    @NSManaged public var amount: Double
    public var categoryRaw: String {
        get { stringValue(forKey: "categoryRaw") }
        set { setValue(newValue, forKey: "categoryRaw") }
    }
    /// Optional title ("Airport parking"); empty shows the category.
    public var name: String {
        get { stringValue(forKey: "name") }
        set { setValue(newValue, forKey: "name") }
    }
    public var notes: String {
        get { stringValue(forKey: "notes") }
        set { setValue(newValue, forKey: "notes") }
    }
    public var odometer: Double? {
        get { optionalValue(forKey: "odometer") }
        set { setOptionalValue(newValue, forKey: "odometer") }
    }
    @NSManaged public var repeatRaw: String?
    /// The last day a repeating cost can fall on; nil while it is ongoing.
    @NSManaged public var repeatEndDate: Date?
    @NSManaged public var receiptData: Data?
    @NSManaged public var pdfData: Data?
    @NSManaged public var vehicle: Vehicle?

    public var category: ExpenseCategory {
        get { ExpenseCategory(rawValue: categoryRaw) ?? .other }
        set { categoryRaw = newValue.rawValue }
    }

    public var repeats: ExpenseRepeat? {
        get { repeatRaw.flatMap { ExpenseRepeat(rawValue: $0) } }
        set { repeatRaw = newValue?.rawValue }
    }

    public var title: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? category.displayName : trimmed
    }

    public convenience init(id: UUID = UUID(), date: Date = .now, amount: Double, category: ExpenseCategory, name: String = "", notes: String = "", odometer: Double? = nil, repeats: ExpenseRepeat? = nil, repeatEndDate: Date? = nil, receiptData: Data? = nil, vehicle: Vehicle? = nil) {
        self.init(entity: FuelLogManagedObjectModel.entity(named: "VehicleExpense"), insertInto: vehicle?.managedObjectContext)
        adoptRelated(vehicle)
        self.id = id
        self.date = date
        self.amount = amount
        self.categoryRaw = category.rawValue
        self.name = name
        self.notes = notes
        self.odometer = odometer
        self.repeatRaw = repeats?.rawValue
        self.repeatEndDate = repeatEndDate
        self.receiptData = receiptData
        self.vehicle = vehicle
    }

    /// Every payment made up to `now`, oldest first, within `interval` when
    /// one is given (its end is exclusive).
    public func paymentDates(in interval: DateInterval? = nil, now: Date = .now) -> [Date] {
        ExpenseSchedule.dates(start: date, repeats: repeats, end: repeatEndDate, in: interval, now: now)
    }

    public func total(in interval: DateInterval? = nil, now: Date = .now) -> Double {
        Double(paymentDates(in: interval, now: now).count) * amount
    }

    /// The next payment after `now`, for a repeating cost that hasn't ended.
    public func nextPayment(after now: Date = .now) -> Date? {
        ExpenseSchedule.next(start: date, repeats: repeats, end: repeatEndDate, after: now)
    }
}

/// The dates of a repeating cost. Pure, and always counted in Western months
/// so every device and every person sharing the car gets the same payments.
public enum ExpenseSchedule {
    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }

    /// Payment `index`, counted from the start date rather than from the one
    /// before, so a cost on the 31st returns to the 31st after February.
    private static func payment(_ index: Int, start: Date, repeats: ExpenseRepeat) -> Date? {
        calendar.date(byAdding: .month, value: index * repeats.months, to: start)
    }

    static func dates(start: Date, repeats: ExpenseRepeat?, end: Date?, in interval: DateInterval?, now: Date) -> [Date] {
        func isWanted(_ date: Date) -> Bool {
            guard let interval else { return true }
            return date >= interval.start && date < interval.end
        }
        guard let repeats else {
            // A single cost counts from the day it is dated.
            return isWanted(start) ? [start] : []
        }
        // The end is a day: a payment later that same day still counts.
        let lastDay = end.map { calendar.startOfDay(for: $0).addingTimeInterval(86_400 - 1) }
        var result: [Date] = []
        // 100 years of months; stops a corrupt date from looping forever.
        for index in 0..<1_200 {
            guard let date = payment(index, start: start, repeats: repeats), date <= now else { break }
            if let lastDay, date > lastDay { break }
            if let interval, date >= interval.end { break }
            if isWanted(date) { result.append(date) }
        }
        return result
    }

    static func next(start: Date, repeats: ExpenseRepeat?, end: Date?, after now: Date) -> Date? {
        guard let repeats else { return nil }
        let lastDay = end.map { calendar.startOfDay(for: $0).addingTimeInterval(86_400 - 1) }
        for index in 0..<1_200 {
            guard let date = payment(index, start: start, repeats: repeats) else { return nil }
            if let lastDay, date > lastDay { return nil }
            if date > now { return date }
        }
        return nil
    }
}

// MARK: - Per vehicle

public extension Vehicle {
    /// Everything spent besides fuel and services, up to `now`.
    func expenseCost(in interval: DateInterval? = nil, now: Date = .now) -> Double {
        (expenses ?? []).reduce(0) { $0 + $1.total(in: interval, now: now) }
    }

    /// The same, split by category, dearest first.
    func expenseCostByCategory(in interval: DateInterval? = nil, now: Date = .now) -> [(category: ExpenseCategory, total: Double)] {
        Dictionary(grouping: expenses ?? [], by: \.category)
            .map { (category: $0.key, total: $0.value.reduce(0) { $0 + $1.total(in: interval, now: now) }) }
            .filter { $0.total > 0 }
            .sorted { ($0.total, $1.category.rawValue) > ($1.total, $0.category.rawValue) }
    }

    /// Value lost since it was bought; nil until both figures are known.
    /// Negative for a car that gained value.
    var depreciation: Double? {
        guard let purchasePrice, purchasePrice > 0, let currentValue else { return nil }
        return purchasePrice - currentValue
    }
}
