//
//  OwnershipCost.swift
//  Fuel Log
//
//  What a vehicle costs altogether over a period: fuel, charging, services,
//  the other expenses and the value it lost. Plain arithmetic, so the
//  Expenses screen, the year review and the assistant share one answer.
//

import SwiftUI
import FuelLogShared

struct OwnershipCost {
    enum Kind: Hashable {
        case fuel, charging, service, expense(ExpenseCategory), depreciation

        var title: String {
            switch self {
            case .fuel: return String(localized: "Fuel")
            case .charging: return String(localized: "Charging")
            case .service: return String(localized: "Service")
            case .expense(let category): return category.displayName
            case .depreciation: return String(localized: "Value Lost")
            }
        }

        var icon: String {
            switch self {
            case .fuel: return "fuelpump.fill"
            case .charging: return "bolt.fill"
            case .service: return "wrench.and.screwdriver.fill"
            case .expense(let category): return category.icon
            case .depreciation: return "chart.line.downtrend.xyaxis"
            }
        }

        var color: Color {
            switch self {
            case .fuel: return .blue
            case .charging: return .green
            case .service: return .orange
            case .expense(let category): return category.color
            case .depreciation: return .gray
            }
        }
    }

    struct Item: Identifiable {
        let kind: Kind
        let amount: Double
        var id: Kind { kind }
    }

    /// Dearest first; nothing that cost nothing.
    let items: [Item]
    /// Loan or lease payments left out because the value lost is counted:
    /// paying off a car and the car losing value are the same money twice.
    let skippedLoanPayments: Double
    let distance: Double?
    /// Months the figures cover, at least one.
    let months: Double

    var total: Double { items.reduce(0) { $0 + $1.amount } }
    var perMonth: Double { total / months }
    var perDistance: Double? { distance.map { total / $0 } }

    init(vehicle: Vehicle, interval: DateInterval?, includesServices: Bool = true, now: Date = .now) {
        let spend = FuelSpendSummary(vehicle: vehicle, interval: interval)
        let services = includesServices ? (vehicle.services ?? []).filter { interval?.containsExclusive($0.date) ?? true } : []
        let valueLost = vehicle.depreciation(in: interval, now: now) ?? 0
        var items = [
            Item(kind: .fuel, amount: spend.fuelCost),
            Item(kind: .charging, amount: spend.chargeCost),
            Item(kind: .service, amount: services.reduce(0) { $0 + $1.cost }),
            Item(kind: .depreciation, amount: valueLost),
        ]
        var skipped = 0.0
        for entry in vehicle.expenseCostByCategory(in: interval, now: now) {
            if entry.category == .finance && valueLost > 0 {
                skipped = entry.total
            } else {
                items.append(Item(kind: .expense(entry.category), amount: entry.total))
            }
        }
        self.items = items.filter { $0.amount > 0 }.sorted { $0.amount > $1.amount }
        skippedLoanPayments = skipped
        distance = vehicle.distanceDriven(in: interval)

        let firstDay = ((vehicle.fillUps ?? []).map(\.date) + (vehicle.services ?? []).map(\.date) + (vehicle.expenses ?? []).map(\.date)
            + (valueLost > 0 ? [vehicle.purchaseDate].compactMap { $0 } : [])).min() ?? now
        let start = max(firstDay, interval?.start ?? firstDay)
        let end = min(now, interval?.end ?? now)
        months = max(1, end.timeIntervalSince(start) / (86_400 * 365.25 / 12))
    }
}

extension ExpenseCategory {
    var color: Color {
        switch self {
        case .insurance: return .indigo
        case .finance: return .teal
        case .registration: return .cyan
        case .parking: return .purple
        case .tolls: return .brown
        case .carWash: return .mint
        case .accessories: return .pink
        case .fine: return .red
        case .roadside: return .yellow
        case .other: return .secondary
        }
    }
}

extension Vehicle {
    /// Distance covered in the period, from every odometer reading on record.
    /// Counted from the last reading before the period when there is one, so
    /// the first drive of the year isn't lost.
    func distanceDriven(in interval: DateInterval?) -> Double? {
        let readings = (fillUps ?? []).compactMap { fill in fill.odometer.map { (fill.date, $0) } }
            + (services ?? []).compactMap { $0.odometer > 0 ? ($0.date, $0.odometer) : nil }
            + (expenses ?? []).compactMap { expense in expense.odometer.map { (expense.date, $0) } }
        let inside = readings.filter { interval?.containsExclusive($0.0) ?? true }.map(\.1)
        guard let last = inside.max(), let firstInside = inside.min() else { return nil }
        let before = interval.flatMap { interval in
            readings.filter { $0.0 < interval.start }.max { $0.0 < $1.0 }?.1
        }
        // A reading before that is higher than the first one inside is a typo
        // or another odometer; don't measure from it.
        let first = before.map { $0 <= firstInside ? $0 : firstInside } ?? firstInside
        return last > first ? last - first : nil
    }

    /// Value lost during the period, spread evenly from the purchase to today.
    /// Without a purchase date only the whole loss is known, so a part of it
    /// can't be given.
    func depreciation(in interval: DateInterval?, now: Date = .now) -> Double? {
        guard let depreciation, depreciation > 0 else { return nil }
        guard let interval else { return depreciation }
        guard let purchaseDate, purchaseDate < now else { return nil }
        let start = max(interval.start, purchaseDate), end = min(interval.end, now)
        guard end > start else { return nil }
        return depreciation * end.timeIntervalSince(start) / now.timeIntervalSince(purchaseDate)
    }
}
