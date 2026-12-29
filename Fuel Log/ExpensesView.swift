//
//  ExpensesView.swift
//  Fuel Log
//
//  A vehicle's costs in one place, opened from the dashboard: what it costs
//  altogether over a period, the costs that come back by themselves, and
//  everything else that was paid.
//

import SwiftUI
import CoreData
import FuelLogShared

struct ExpensesView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var vehicle: Vehicle
    /// Fetched rather than read off the vehicle: an edited amount changes the
    /// expense only, and the totals above it have to follow.
    @FetchRequest private var expenses: FetchedResults<VehicleExpense>
    @AppStorage(ServiceLogging.storageKey) private var serviceLoggingEnabled: Bool = true
    @State private var period: ReportPeriod = .thisYear
    @State private var editing: ExpenseEdit?

    /// nil expense = adding.
    private struct ExpenseEdit: Identifiable {
        let expense: VehicleExpense?
        var id: String { expense?.objectID.uriRepresentation().absoluteString ?? "new" }
    }

    private static let periods: [ReportPeriod] = [.thisMonth, .lastMonth, .thisYear, .lastYear, .allTime]

    init(vehicle: Vehicle) {
        self.vehicle = vehicle
        _expenses = FetchRequest(sortDescriptors: [NSSortDescriptor(key: "date", ascending: false)], predicate: NSPredicate(format: "vehicle == %@", vehicle))
    }

    var body: some View {
        let interval = period.dateInterval()
        let cost = OwnershipCost(vehicle: vehicle, interval: interval, includesServices: serviceLoggingEnabled)
        let repeating = expenses.filter { $0.repeats != nil }.sorted { ($0.nextPayment() ?? .distantFuture) < ($1.nextPayment() ?? .distantFuture) }
        let single = expenses.filter { $0.repeats == nil && (interval?.containsExclusive($0.date) ?? true) }

        List {
            Section {
                Picker("Period", selection: $period) {
                    ForEach(Self.periods, id: \.self) { Text($0.displayName).tag($0) }
                }
                OwnershipCostSummary(cost: cost, vehicle: vehicle)
                ForEach(cost.items) { item in
                    OwnershipCostRow(item: item, total: cost.total, currencyCode: vehicle.currencyRaw)
                }
            } header: {
                Text("Total Cost")
            } footer: {
                footer(for: cost)
            }

            if !repeating.isEmpty {
                Section("Repeating") {
                    ForEach(repeating, id: \.objectID) { row($0) }
                        .onDelete { offsets in ExpenseEditor.delete(offsets.map { repeating[$0] }, from: vehicle) }
                }
            }

            Section {
                ForEach(single, id: \.objectID) { row($0) }
                    .onDelete { offsets in ExpenseEditor.delete(offsets.map { single[$0] }, from: vehicle) }
                Button { editing = ExpenseEdit(expense: nil) } label: { Label("Add Expense", systemImage: "plus.circle") }
            } header: {
                Text("Expenses")
            } footer: {
                if expenses.isEmpty {
                    Text("Parking, tolls, insurance, car washes: everything besides fuel and services.")
                }
            }

            Section {
                NavigationLink { YearReviewView(vehicle: vehicle) } label: { Label("Year in Review", systemImage: "calendar") }
            }
        }
        .formTitle(Text("Expenses"))
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
            ToolbarItem(placement: .primaryAction) {
                Button { editing = ExpenseEdit(expense: nil) } label: { Label("Add Expense", systemImage: "plus") }
            }
        }
        // On the List, never on a Section or a row.
        .sheet(item: $editing) { edit in ExpenseEditor(vehicle: vehicle, expense: edit.expense) }
    }

    private func row(_ expense: VehicleExpense) -> some View {
        Button { editing = ExpenseEdit(expense: expense) } label: {
            ExpenseRow(expense: expense, currencyCode: vehicle.currencyRaw)
        }
        .foregroundStyle(.primary)
        .accessibilityHint("Edits this expense")
        .macContextMenu {
            Button(role: .destructive) { ExpenseEditor.delete([expense], from: vehicle) } label: { Label("Delete", systemImage: "trash") }
        }
    }

    @ViewBuilder
    private func footer(for cost: OwnershipCost) -> some View {
        if cost.skippedLoanPayments > 0 {
            Text("Loan payments (\(cost.skippedLoanPayments.formatted(.currency(code: vehicle.currencyRaw)))) aren't added: the value lost already covers what the vehicle cost you.")
        } else if vehicle.depreciation == nil {
            Text("Add the purchase price and current value in Settings › Garage to count the value it loses.")
        } else if vehicle.purchaseDate == nil && period != .allTime {
            Text("Add the purchase date in Settings › Garage to spread the value lost over each year.")
        }
    }
}

/// The big number, what it comes to per mile and per month, and a bar split
/// by kind of cost.
private struct OwnershipCostSummary: View {
    let cost: OwnershipCost
    let vehicle: Vehicle

    private func money(_ value: Double) -> String { value.formatted(.currency(code: vehicle.currencyRaw)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(money(cost.total))
                .font(.largeTitle.weight(.bold))
                .monospacedDigit()
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            if cost.total > 0 {
                VStack(alignment: .leading, spacing: 2) {
                    if let perDistance = cost.perDistance {
                        Text(vehicle.odometerUnit == .miles ? "\(money(perDistance)) per mile" : "\(money(perDistance)) per kilometer")
                    }
                    Text("\(money(cost.perMonth)) a month")
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                GeometryReader { proxy in
                    HStack(spacing: 2) {
                        ForEach(cost.items) { item in
                            item.kind.color
                                .frame(width: max(2, (proxy.size.width - 2 * CGFloat(cost.items.count - 1)) * item.amount / cost.total))
                        }
                    }
                }
                .frame(height: 12)
                .clipShape(Capsule())
                .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}

private struct OwnershipCostRow: View {
    @ScaledMetric(relativeTo: .body) private var iconWidth: CGFloat = 26
    @Environment(\.dynamicTypeSize) private var typeSize
    /// "57%"; anything counted but under half a percent is "<1%", not "0%".
    private var share: String {
        let share = item.amount / total
        return (share < 0.005 ? "<" : "") + max(share, 0.01).formatted(.percent.precision(.fractionLength(0)))
    }

    let item: OwnershipCost.Item
    let total: Double
    let currencyCode: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: item.kind.icon)
                .foregroundStyle(item.kind.color)
                .frame(width: iconWidth)
                .accessibilityHidden(true)
            // Side by side while it fits; at the accessibility sizes the
            // amount goes under the name, so neither breaks mid-word.
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 12))
            layout {
            Text(item.kind.title)
            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 2) {
                Text(item.amount.formatted(.currency(code: currencyCode))).monospacedDigit()
                Text(verbatim: share)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct ExpenseRow: View {
    @ScaledMetric(relativeTo: .body) private var iconWidth: CGFloat = 26
    @Environment(\.dynamicTypeSize) private var typeSize
    @ObservedObject var expense: VehicleExpense
    let currencyCode: String

    private var amount: some View {
        Text(expense.amount.formatted(.currency(code: currencyCode))).monospacedDigit()
    }

    /// "12 Dec 2026", or for a repeating cost its rhythm and next payment.
    private var detail: String {
        guard let repeats = expense.repeats else { return expense.date.formatted(date: .abbreviated, time: .omitted) }
        guard let next = expense.nextPayment() else {
            // Its last payment is behind it.
            let last = expense.repeatEndDate ?? expense.date
            return "\(repeats.displayName) · " + String(localized: "until \(last.formatted(date: .abbreviated, time: .omitted))")
        }
        return "\(repeats.displayName) · " + String(localized: "next \(next.formatted(date: .abbreviated, time: .omitted))")
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: expense.category.icon)
                .foregroundStyle(expense.category.color)
                .frame(width: iconWidth)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(expense.title)
                    if expense.pdfData != nil {
                        Image(systemName: "doc.text")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .accessibilityLabel("Has a PDF")
                    }
                    if expense.receiptData != nil {
                        Image(systemName: "photo")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .accessibilityLabel("Has a photo")
                    }
                }
                Text(detail).font(.caption).foregroundStyle(.secondary)
                if typeSize.isAccessibilitySize { amount }
            }
            Spacer(minLength: 0)
            if !typeSize.isAccessibilitySize { amount }
            Image(systemName: "chevron.forward")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
