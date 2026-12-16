//
//  FuelBudget.swift
//  FuelLogShared
//
//  A vehicle's monthly fuel budget measured against what it has spent so
//  far this month. Pure over the numbers, so the dashboard card, the Spend
//  widget, Siri and the watch all describe the same state.
//

import Foundation

public struct BudgetProgress: Equatable, Sendable {
    /// The monthly target, in the vehicle's currency. Always greater than zero.
    public let budget: Double
    /// Fuel and charging spend so far this month.
    public let spent: Double
    /// Share of the month already gone, 0...1: the pace the spend "should" be at.
    public let monthElapsed: Double

    public init(budget: Double, spent: Double, monthElapsed: Double) {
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
    /// Fuel and charging spend inside `interval` (half-open, so midnight on
    /// the first belongs to one month only). The figure a budget is
    /// measured against.
    func fillUpSpend(in interval: DateInterval) -> Double {
        (fillUps ?? [])
            .filter { $0.date >= interval.start && $0.date < interval.end }
            .map(\.totalCost)
            .reduce(0, +)
    }

    /// Progress against `monthlyBudget` for the month containing `now`, or
    /// nil when no budget is set.
    func budgetProgress(now: Date = .now, calendar: Calendar = .current) -> BudgetProgress? {
        guard let budget = monthlyBudget, budget > 0,
              let month = calendar.dateInterval(of: .month, for: now) else { return nil }
        return BudgetProgress(budget: budget,
                              spent: fillUpSpend(in: month),
                              monthElapsed: BudgetProgress.monthElapsed(now: now, calendar: calendar))
    }
}
