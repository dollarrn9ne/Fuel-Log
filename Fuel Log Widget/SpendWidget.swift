import WidgetKit
import SwiftUI
import FuelLogShared

// MARK: - Spend Widget

struct SpendEntry: TimelineEntry {
    let date: Date
    let vehicle: FuelLogWidgetVehicle?
}

struct SpendProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> SpendEntry {
        SpendEntry(date: Date(), vehicle: .placeholder)
    }

    func snapshot(for configuration: VehicleSelectionIntent, in context: Context) async -> SpendEntry {
        makeEntry(for: configuration)
    }

    func timeline(for configuration: VehicleSelectionIntent, in context: Context) async -> Timeline<SpendEntry> {
        let entry = makeEntry(for: configuration)
        let refresh = Calendar.current.date(byAdding: .hour, value: 3, to: Date()) ?? Date().addingTimeInterval(3 * 3600)
        return Timeline(entries: [entry], policy: .after(WidgetRefresh.capped(refresh)))
    }

    private func makeEntry(for configuration: VehicleSelectionIntent) -> SpendEntry {
        let snapshot = WidgetSnapshotStore.load()
        return SpendEntry(date: Date(), vehicle: selectedVehicle(from: configuration, fallback: snapshot))
    }
}

struct SpendWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SpendEntry

    private var spendText: String? {
        guard let v = entry.vehicle else { return nil }
        return WidgetFormatting.currency(v.monthSpend(now: entry.date), raw: v.currencyRaw)
    }

    /// The vehicle's budgets (fuel, charging, or both for a plug-in),
    /// measured against the calendar at render time.
    private var budgets: [BudgetProgress] { entry.vehicle?.budgetProgresses(now: entry.date) ?? [] }

    /// "Fuel" / "Charging", only needed when both budgets are shown.
    private static func kindLabel(_ kind: BudgetKind) -> Text {
        switch kind {
        case .fuel: return Text("Fuel")
        case .charging: return Text("Charging")
        }
    }

    private static func tint(_ level: BudgetProgress.Level) -> Color {
        switch level {
        case .onTrack: return .green
        case .warning: return .orange
        case .over: return .red
        }
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: family == .accessoryInline ? .center : .leading)
            .fuelLogWidgetBackground(family)
    }

    @ViewBuilder private var content: some View {
        switch family {
        case .accessoryInline: inlineView
        case .accessoryCircular: circularView
        case .accessoryRectangular: rectangularView
        default: homeView
        }
    }

    @ViewBuilder private var homeView: some View {
        if let vehicle = entry.vehicle, let spend = spendText {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Image(systemName: "dollarsign.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text("This Month")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)

                Text(spend)
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .tracking(-0.6)
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)

                if !budgets.isEmpty {
                    ForEach(budgets, id: \.kind) { budget in
                        WidgetBudgetBar(fraction: budget.fraction, tint: Self.tint(budget.level))
                            .padding(.vertical, 2)
                        HStack(spacing: 4) {
                            if budgets.count > 1 {
                                Self.kindLabel(budget.kind)
                                    .foregroundStyle(.secondary)
                            }
                            Text(budget.statusText(currencyCode: vehicle.currencyRaw))
                                .foregroundStyle(Self.tint(budget.level))
                        }
                        .font(.caption2.weight(.semibold))
                        .lineLimit(1)
                    }
                } else {
                    Text("Fuel & fuel add-ons")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }

                Text(vehicle.name)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: "dollarsign.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                (entry.vehicle == nil ? Text("Add a vehicle.") : Text("No fill-ups this month."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var inlineView: some View {
        if let spend = spendText {
            Label("\(spend) this month", systemImage: "dollarsign.circle.fill")
        } else {
            Label("No spend yet", systemImage: "dollarsign.circle.fill")
        }
    }

    @ViewBuilder private var circularView: some View {
        VStack(spacing: 0) {
            if let spend = spendText {
                Text(spend)
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .minimumScaleFactor(0.4)
                    .lineLimit(1)
                Text("mo")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
            } else {
                Image(systemName: "dollarsign.circle.fill").font(.title3)
            }
        }
    }

    @ViewBuilder private var rectangularView: some View {
        VStack(alignment: .leading, spacing: 2) {
            Label("This Month", systemImage: "dollarsign.circle.fill")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            if let vehicle = entry.vehicle, let spend = spendText {
                Text(spend).font(.headline)
                if budgets.count == 1, let budget = budgets.first {
                    WidgetBudgetBar(fraction: budget.fraction, tint: .primary)
                    Text(budget.statusText(currencyCode: vehicle.currencyRaw))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else if budgets.count > 1 {
                    // Two budgets in the lock-screen rectangle: a short bar
                    // each, then the label and status on the same line.
                    ForEach(budgets, id: \.kind) { budget in
                        HStack(spacing: 4) {
                            WidgetBudgetBar(fraction: budget.fraction, tint: .primary)
                                .frame(width: 28)
                            Self.kindLabel(budget.kind)
                                .foregroundStyle(.secondary)
                            Text(budget.statusText(currencyCode: vehicle.currencyRaw))
                        }
                        .font(.caption2)
                        .lineLimit(1)
                    }
                } else {
                    Text(vehicle.name)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            } else {
                Text("No fill-ups this month").font(.caption)
            }
        }
    }
}

/// Thin budget bar; the fill is capped so an overspent month reads as full.
private struct WidgetBudgetBar: View {
    let fraction: Double
    let tint: Color

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.12))
                Capsule().fill(tint).frame(width: max(fraction > 0 ? 4 : 0, proxy.size.width * min(1, max(0, fraction))))
            }
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }
}

struct SpendWidget: Widget {
    static let kind = "SpendWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: Self.kind, intent: VehicleSelectionIntent.self, provider: SpendProvider()) { entry in
            SpendWidgetView(entry: entry)
        }
        .configurationDisplayName("Monthly Spend")
        .description("Shows how much you've spent on fuel this month.")
        .supportedFamilies([.systemSmall, .accessoryInline, .accessoryCircular, .accessoryRectangular])
    }
}
