//
//  FuelBudget.swift
//  FuelLogShared
//
//  A vehicle's monthly budgets measured against what it has spent so far
//  this month. A combustion car has one budget (fuel), an EV has one
//  (charging) and a plug-in hybrid has both, tracked separately because the
//  two sides run on different rhythms. Pure over the numbers, so the
//  dashboard card, the Spend widget, Siri, the watch and the budget alerts
//  all describe the same state.
//

import Foundation

/// Which spending a budget covers. Fuel fill-ups are every log that is not
/// in kWh; charging is the kWh ones.
public enum BudgetKind: String, Codable, CaseIterable, Sendable {
    case fuel
    case charging

    /// The budgets a vehicle of this fuel type can have, in display order.
    public static func kinds(for fuelType: FuelType) -> [BudgetKind] {
        switch fuelType {
        case .electric: return [.charging]
        case .plugInHybrid, .rangeExtender: return [.fuel, .charging]
        case .gas, .diesel, .flexFuel, .hydrogen, .lpg, .cng: return [.fuel]
        }
    }

    /// Whether `fillUp` counts toward this kind of budget.
    public func includes(_ fillUp: FillUp) -> Bool {
        switch self {
        case .fuel: return fillUp.unit != .kwh
        case .charging: return fillUp.unit == .kwh
        }
    }
}

public struct BudgetProgress: Equatable, Sendable {
    public let kind: BudgetKind
    /// The monthly target, in the vehicle's currency. Always greater than zero.
    public let budget: Double
    /// Spend of this kind so far this month.
    public let spent: Double
    /// Share of the month already gone, 0...1: the pace the spend "should" be at.
    public let monthElapsed: Double

    public init(kind: BudgetKind = .fuel, budget: Double, spent: Double, monthElapsed: Double) {
        self.kind = kind
        self.budget = budget
        self.spent = spent
        self.monthElapsed = min(1, max(0, monthElapsed))
    }

    /// What is left to spend. Negative once over budget.
    public var remaining: Double { budget - spent }
    /// Spent as a share of the budget. Can exceed 1.
    public var fraction: Double { spent / budget }
    public var isOver: Bool { spent > budget }

    /// How the month is going. Warning when the spend is running ahead of
    /// the calendar by more than a tenth of the budget, or when nine tenths
    /// of it is gone, so the card turns amber before the money runs out.
    public enum Level: Sendable { case onTrack, warning, over }
    public var level: Level {
        if isOver { return .over }
        if fraction >= 0.9 || fraction > monthElapsed + 0.1 { return .warning }
        return .onTrack
    }

    /// "$80 left" or "$20 over", in the vehicle's currency.
    public func statusText(currencyCode: String) -> String {
        let amount = abs(remaining).formatted(.currency(code: currencyCode))
        return isOver
            ? String(localized: "\(amount) over", bundle: sharedLocalizationBundle)
            : String(localized: "\(amount) left", bundle: sharedLocalizationBundle)
    }

    /// "$120 of $200".
    public func summaryText(currencyCode: String) -> String {
        String(localized: "\(spent.formatted(.currency(code: currencyCode))) of \(budget.formatted(.currency(code: currencyCode)))", bundle: sharedLocalizationBundle)
    }

    /// How far through the month `now` is, 0 at the first instant and 1 at
    /// the last. Shared so every surface measures pace the same way.
    public static func monthElapsed(now: Date = .now, calendar: Calendar = .current) -> Double {
        guard let month = calendar.dateInterval(of: .month, for: now), month.duration > 0 else { return 0 }
        return min(1, max(0, now.timeIntervalSince(month.start) / month.duration))
    }
}

public extension Vehicle {
    /// The budgets this vehicle can have, given its fuel type.
    var budgetKinds: [BudgetKind] { BudgetKind.kinds(for: fuelType) }

    /// The stored target for `kind`, or nil when none is set.
    func monthlyBudget(for kind: BudgetKind) -> Double? {
        switch kind {
        case .fuel: return monthlyBudget
        case .charging: return monthlyChargingBudget
        }
    }

    func setMonthlyBudget(_ value: Double?, for kind: BudgetKind) {
        switch kind {
        case .fuel: monthlyBudget = value
        case .charging: monthlyChargingBudget = value
        }
    }

    /// True when at least one applicable budget is set, so views can decide
    /// whether to make room for the card at all.
    var hasBudget: Bool {
        budgetKinds.contains { (monthlyBudget(for: $0) ?? 0) > 0 }
    }

    /// Spend inside `interval` (half-open, so midnight on the first belongs
    /// to one month only), limited to one kind of fill-up or, with nil, all
    /// of them. Services never count.
    func fillUpSpend(in interval: DateInterval, kind: BudgetKind? = nil) -> Double {
        (fillUps ?? [])
            .filter { $0.date >= interval.start && $0.date < interval.end }
            .filter { kind?.includes($0) ?? true }
            .map(\.totalCost)
            .reduce(0, +)
    }

    /// Progress against one kind of budget for the month containing `now`,
    /// or nil when that budget is not set or does not apply to this vehicle.
    func budgetProgress(for kind: BudgetKind, now: Date = .now, calendar: Calendar = .current) -> BudgetProgress? {
        guard budgetKinds.contains(kind),
              let budget = monthlyBudget(for: kind), budget > 0,
              let month = calendar.dateInterval(of: .month, for: now) else { return nil }
        return BudgetProgress(kind: kind,
                              budget: budget,
                              spent: fillUpSpend(in: month, kind: kind),
                              monthElapsed: BudgetProgress.monthElapsed(now: now, calendar: calendar))
    }

    /// Every budget that is set, in display order: fuel first, then charging.
    func budgetProgresses(now: Date = .now, calendar: Calendar = .current) -> [BudgetProgress] {
        budgetKinds.compactMap { budgetProgress(for: $0, now: now, calendar: calendar) }
    }
}
