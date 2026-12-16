//
//  FuelBudgetCard.swift
//  Fuel Log
//
//  Dashboard card for the vehicle's monthly budgets: spent against each
//  target, what is left, and a bar whose colour follows BudgetProgress.Level.
//  One row per budget, so a plug-in hybrid shows fuel and charging apart.
//  Shown only while a budget is set (Settings > Fuel Budget).
//

import SwiftUI
import FuelLogShared

struct FuelBudgetCard: View {
    @ObservedObject var vehicle: Vehicle

    var body: some View {
        let progresses = vehicle.budgetProgresses()
        if !progresses.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(progresses, id: \.kind) { progress in
                    row(progress)
                }
            }
            .padding()
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
    }

    private func row(_ progress: BudgetProgress) -> some View {
        let code = vehicle.currencyRaw
        let tint = Self.tint(for: progress.level)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: Self.icon(for: progress.kind))
                    .foregroundStyle(tint)
                    .font(.title3)
                    // Fixed width so the fuel and charging rows' text lines up
                    // even though the banknote and bolt glyphs differ in width.
                    .frame(width: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Self.title(for: progress.kind)
                        .font(.subheadline.weight(.heavy))
                        .foregroundStyle(.secondary)
                    Text(progress.summaryText(currencyCode: code))
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                }
                Spacer(minLength: 8)
                Text(progress.statusText(currencyCode: code))
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(tint)
                    .monospacedDigit()
                    .multilineTextAlignment(.trailing)
            }
            BudgetBar(fraction: progress.fraction, tint: tint)
        }
        .accessibilityElement(children: .combine)
    }

    static func tint(for level: BudgetProgress.Level) -> Color {
        switch level {
        case .onTrack: return .green
        case .warning: return .orange
        case .over: return .red
        }
    }

    /// All-caps card title, matching the other dashboard cards.
    static func title(for kind: BudgetKind) -> Text {
        switch kind {
        case .fuel: return Text("FUEL BUDGET")
        case .charging: return Text("CHARGING BUDGET")
        }
    }

    static func icon(for kind: BudgetKind) -> String {
        switch kind {
        case .fuel: return "banknote.fill"
        case .charging: return "bolt.fill"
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
#Preview("Plug-in budgets") {
    let vehicle = Vehicle(name: "Preview", fuelType: .plugInHybrid, currency: .usd)
    vehicle.monthlyBudget = 200
    vehicle.monthlyChargingBudget = 60
    return FuelBudgetCard(vehicle: vehicle).padding()
}
#endif
