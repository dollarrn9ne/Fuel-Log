//
//  IntentSnippets.swift
//  Fuel Log
//
//  Cards Siri and Shortcuts show under a spoken answer. Display-only: the
//  numbers are computed by the intent and passed in.
//

import SwiftUI
import FuelLogShared

struct FuelSpendSnippetView: View {
    let vehicleName: String
    let periodName: String
    let summary: FuelSpendSummary
    let currencyCode: String
    let fuelUnitName: String
    /// Set only for this month's answer, when the vehicle has budgets.
    var budgets: [BudgetProgress] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "fuelpump.fill").foregroundStyle(Color.accentColor)
                Text(vehicleName).font(.headline)
                Spacer()
                Text(periodName).font(.subheadline).foregroundStyle(.secondary)
            }
            Text(summary.totalCost.formatted(.currency(code: currencyCode)))
                .font(.system(.largeTitle, design: .rounded).weight(.bold))
                .tracking(-0.7)
            ForEach(budgets, id: \.kind) { budget in
                let tint = FuelBudgetCard.tint(for: budget.level)
                if budgets.count > 1 {
                    FuelBudgetCard.title(for: budget.kind)
                        .font(.caption.weight(.heavy))
                        .foregroundStyle(.secondary)
                }
                BudgetBar(fraction: budget.fraction, tint: tint)
                HStack {
                    Text(budget.summaryText(currencyCode: currencyCode)).foregroundStyle(.secondary)
                    Spacer()
                    Text(budget.statusText(currencyCode: currencyCode)).foregroundStyle(tint).fontWeight(.semibold)
                }
                .font(.subheadline)
                .monospacedDigit()
            }
            if summary.entryCount == 0 {
                Text("Nothing logged in this period.").foregroundStyle(.secondary)
            }
            if summary.fillUpCount > 0 {
                snippetRow(icon: "fuelpump", title: Text("\(summary.fillUpCount) fill-ups"),
                           detail: "\(VehicleFacts.volume(summary.fuelVolume)) \(fuelUnitName)",
                           amount: summary.fuelCost.formatted(.currency(code: currencyCode)))
            }
            if summary.chargeCount > 0 {
                snippetRow(icon: "bolt.fill", title: Text("\(summary.chargeCount) charging sessions"),
                           detail: "\(VehicleFacts.volume(summary.energyKWh)) kWh",
                           amount: summary.chargeCost.formatted(.currency(code: currencyCode)))
            }
        }
        .padding()
    }
}

struct VehicleStatusSnippetView: View {
    let vehicleName: String
    let odometerText: String?
    let efficiencyText: String?
    let maintenanceText: String
    let maintenanceDue: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "car.fill").foregroundStyle(Color.accentColor)
                Text(vehicleName).font(.headline)
            }
            if let odometerText {
                snippetRow(icon: "gauge.with.dots.needle.50percent", title: Text("Odometer"), detail: nil, amount: odometerText)
            }
            if let efficiencyText {
                snippetRow(icon: "leaf.fill", title: Text("Average"), detail: nil, amount: efficiencyText)
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: maintenanceDue ? "exclamationmark.triangle.fill" : "wrench.and.screwdriver.fill")
                    .foregroundStyle(maintenanceDue ? Color.orange : Color.secondary)
                    .frame(width: 20)
                Text(maintenanceText).font(.subheadline)
            }
        }
        .padding()
    }
}

@ViewBuilder
private func snippetRow(icon: String, title: Text, detail: String?, amount: String) -> some View {
    HStack(spacing: 8) {
        Image(systemName: icon).foregroundStyle(.secondary).frame(width: 20)
        title.font(.subheadline)
        if let detail {
            Text(detail).font(.subheadline).foregroundStyle(.secondary)
        }
        Spacer()
        Text(amount).font(.subheadline.weight(.semibold)).monospacedDigit()
    }
}
