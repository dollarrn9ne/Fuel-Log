//
//  FuelBudgetCard.swift
//  Fuel Log
//
//  Dashboard card for the vehicle's monthly fuel budget: spent against the
//  target, what is left, and a bar whose colour follows BudgetProgress.Level.
//  Shown only while a budget is set (see Edit Vehicle).
//

import SwiftUI
import FuelLogShared

struct FuelBudgetCard: View {
    @ObservedObject var vehicle: Vehicle

    var body: some View {
        if let progress = vehicle.budgetProgress() {
            card(progress)
        }
    }

    private func card(_ progress: BudgetProgress) -> some View {
        let code = vehicle.currencyRaw
        let tint = Self.tint(for: progress.level)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: "banknote.fill")
                    .foregroundStyle(tint)
                    .font(.title3)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("FUEL BUDGET")
                        .font(.subheadline.weight(.heavy))
                        .foregroundStyle(.secondary)
                    Text("\(progress.spent.formatted(.currency(code: code))) of \(progress.budget.formatted(.currency(code: code)))")
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                }
                Spacer(minLength: 8)
                Text(Self.statusText(progress, code: code))
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(tint)
                    .monospacedDigit()
                    .multilineTextAlignment(.trailing)
            }
            BudgetBar(fraction: progress.fraction, tint: tint)
        }
        .padding()
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    /// "$80 left" or "$20 over".
    static func statusText(_ progress: BudgetProgress, code: String) -> String {
        let amount = abs(progress.remaining).formatted(.currency(code: code))
        return progress.isOver ? String(localized: "\(amount) over") : String(localized: "\(amount) left")
    }

    static func tint(for level: BudgetProgress.Level) -> Color {
        switch level {
        case .onTrack: return .green
        case .warning: return .orange
        case .over: return .red
        }
    }
}

/// A thin bar on a neutral track. The fill is capped at the track's width,
/// so an overspent month reads as full and red rather than overflowing.
struct BudgetBar: View {
    let fraction: Double
    let tint: Color

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.12))
                Capsule()
                    .fill(tint)
                    .frame(width: max(fraction > 0 ? 6 : 0, proxy.size.width * min(1, max(0, fraction))))
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

#if DEBUG
#Preview("Fuel budget") {
    let vehicle = Vehicle(name: "Preview", currency: .usd)
    vehicle.monthlyBudget = 200
    return FuelBudgetCard(vehicle: vehicle).padding()
}
#endif
