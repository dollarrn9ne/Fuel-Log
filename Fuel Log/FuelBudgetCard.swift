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
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Icon column width; scales with text so the wide banknote glyph keeps clear of the title.
    @ScaledMetric(relativeTo: .caption) private var iconWidth: CGFloat = 20

    /// Collapsed by default: one slim row of bars, so the card adds almost
    /// nothing to the pill's resting height (on the Duo a taller card pushed
    /// the pill up over the map's controls). Tapping shows the amounts.
    @State private var isExpanded = Self.startsExpanded
    /// Mac store screenshots only: `-DebugBudgetExpanded YES` opens the card,
    /// since nothing can click it for the capture.
    private static var startsExpanded: Bool {
        #if DEBUG && targetEnvironment(macCatalyst)
        UserDefaults.standard.bool(forKey: "DebugBudgetExpanded")
        #else
        false
        #endif
    }
    /// Reports how much taller the card is while expanded (0 when collapsed),
    /// so the dashboard can keep its pill stops at the collapsed layout and
    /// expanding never re-detents the pill or re-fits the map.
    var onExpandedExtraHeight: ((CGFloat) -> Void)? = nil
    @State private var collapsedHeight: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let progresses = vehicle.budgetProgresses()
        if progresses.isEmpty {
            Color.clear.frame(height: 0).onAppear { onExpandedExtraHeight?(0) }
        } else {
            // The whole card is the toggle. Collapsed it shows only the bars;
            // expanded the detail rows replace them (each has its own bar), so
            // no bar is drawn twice. The chevron trails the last bar either way.
            Button {
                withAnimation(reduceMotion ? nil : .snappy) { isExpanded.toggle() }
            } label: {
                VStack(alignment: .leading, spacing: 12) {
                    if isExpanded {
                        ForEach(Array(progresses.enumerated()), id: \.element.kind) { index, progress in
                            row(progress, showsChevron: index == progresses.count - 1)
                        }
                    } else {
                        collapsedBars(progresses)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                    if isExpanded {
                        onExpandedExtraHeight?(max(0, height - collapsedHeight))
                    } else {
                        collapsedHeight = height
                        onExpandedExtraHeight?(0)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Budgets"))
            .accessibilityValue(Text(progresses.map { $0.statusText(currencyCode: vehicle.currencyRaw) }.joined(separator: ", ")))
            .accessibilityHint(isExpanded ? Text("Hides the amounts") : Text("Shows the amounts"))
            .accessibilityAddTraits(.isButton)
        }
    }

    private var chevron: some View {
        Image(systemName: "chevron.down")
            .font(.caption.weight(.bold))
            .foregroundStyle(.secondary)
            .rotationEffect(.degrees(isExpanded ? 180 : 0))
            .accessibilityHidden(true)
    }

    /// One bar per budget side by side, each led by its icon, plus a chevron.
    private func collapsedBars(_ progresses: [BudgetProgress]) -> some View {
        HStack(spacing: 12) {
            ForEach(progresses, id: \.kind) { progress in
                let tint = Self.tint(for: progress.level)
                HStack(spacing: 8) {
                    Image(systemName: Self.icon(for: progress.kind))
                        .font(.caption)
                        .foregroundStyle(tint)
                        .frame(width: iconWidth)
                    BudgetBar(fraction: progress.fraction, tint: tint)
                }
            }
            chevron
        }
        .frame(minHeight: 20)
        .contentShape(Rectangle())
    }

    /// Compact row: title, spend and what's left on one line with a thin bar
    /// under it. When the line doesn't fit (long translations, large text) the
    /// spend drops to a second line instead of wrapping each piece.
    private func row(_ progress: BudgetProgress, showsChevron: Bool = false) -> some View {
        let code = vehicle.currencyRaw
        let tint = Self.tint(for: progress.level)
        let icon = Image(systemName: Self.icon(for: progress.kind))
            .foregroundStyle(tint)
            .frame(width: iconWidth)
            .accessibilityHidden(true)
        let title = Self.title(for: progress.kind)
            .font(.caption.weight(.heavy))
            .foregroundStyle(.secondary)
        let summary = Text(progress.summaryText(currencyCode: code))
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .monospacedDigit()
        let status = Text(progress.statusText(currencyCode: code))
            .font(.caption.weight(.bold))
            .foregroundStyle(tint)
            .monospacedDigit()
        return VStack(alignment: .leading, spacing: 6) {
            if dynamicTypeSize.isAccessibilitySize {
                // Accessibility sizes: one piece per line so nothing breaks mid-word.
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        icon.font(.caption)
                        title
                    }
                    summary
                    status
                }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        icon.font(.caption)
                        title.lineLimit(1)
                        Spacer(minLength: 8)
                        summary.lineLimit(1)
                        status.lineLimit(1)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            icon.font(.caption)
                            title
                            Spacer(minLength: 8)
                            status.multilineTextAlignment(.trailing)
                        }
                        summary.padding(.leading, iconWidth + 8)
                    }
                }
            }
            HStack(spacing: 12) {
                BudgetBar(fraction: progress.fraction, tint: tint)
                if showsChevron { chevron }
            }
        }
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
                    .frame(width: max(fraction > 0 ? 4 : 0, proxy.size.width * min(1, max(0, fraction))))
            }
        }
        .frame(height: 4)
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
