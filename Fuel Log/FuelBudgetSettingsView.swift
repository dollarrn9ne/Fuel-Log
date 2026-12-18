//
//  FuelBudgetSettingsView.swift
//  Fuel Log
//
//  Settings > Fuel Budget: monthly targets per vehicle. Lives here rather
//  than in Edit Vehicle (requested directly) because a budget is something
//  you revisit, not part of what the car is. Every active vehicle gets its
//  own section; a plug-in hybrid gets a fuel field and a charging field,
//  an EV only the charging one (see BudgetKind).
//

import SwiftUI
import CoreData
import FuelLogShared

struct FuelBudgetSettingsView: View {
    @FetchRequest(sortDescriptors: [NSSortDescriptor(key: "name", ascending: true)], predicate: NSPredicate(format: "isArchived == NO"))
    private var vehicles: FetchedResults<Vehicle>
    /// Which field has the keyboard (vehicle + kind). Page-level so one Done
    /// button serves every section, rather than one per field.
    @FocusState private var focusedField: String?
    /// Duo's outer display: Settings keeps its back and close buttons in a
    /// reserved column on the right (see SettingsView.hasReservedTrailingColumn),
    /// so Done joins them there instead of the nav bar.
    @State private var hasReservedTrailingColumn = false

    var body: some View {
        Form {
            if vehicles.isEmpty {
                Text("No vehicles yet. Add one from the dashboard first.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(vehicles.enumerated()), id: \.element.objectID) { index, vehicle in
                VehicleBudgetSection(vehicle: vehicle, showsExplanation: index == vehicles.count - 1, focusedField: $focusedField)
            }
        }
        .navigationTitle("Fuel Budget")
        .navigationBarTitleDisplayMode(.inline)
        // The decimal pad has no Return key, so this is how the keyboard goes
        // away: in the top bar while a field is being edited (requested
        // directly - the keyboard-toolbar Done floated oddly at the bottom),
        // or in the reserved column on Duo's outer display.
        .toolbar {
            if focusedField != nil && !hasReservedTrailingColumn {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { focusedField = nil }
                        .fontWeight(.semibold)
                }
            }
        }
        .onGeometryChange(for: Bool.self, of: { $0.safeAreaInsets.trailing > 70 }, action: { hasReservedTrailingColumn = $0 })
        .overlay(alignment: .bottomTrailing) {
            if hasReservedTrailingColumn && focusedField != nil {
                columnDoneButton
            }
        }
    }

    /// Same glass circle as the column's close button, stacked just above it
    /// (SettingsView.outerDisplayCloseButton: 44 pt, 18 pt from the bottom,
    /// 26 pt from the trailing edge).
    private var columnDoneButton: some View {
        Button { focusedField = nil } label: {
            Image(systemName: "checkmark").font(.title3.weight(.semibold)).foregroundStyle(.primary)
                .frame(width: 44, height: 44)
                .glassCircle()
        }
        .buttonStyle(.pressFeedback)
        .accessibilityLabel(Text("Done"))
        .padding(.bottom, 18 + 44 + 14)
        .padding(.trailing, 26)
        .ignoresSafeArea(.container, edges: [.trailing, .bottom])
    }
}

private struct VehicleBudgetSection: View {
    @ObservedObject var vehicle: Vehicle
    let showsExplanation: Bool
    var focusedField: FocusState<String?>.Binding

    var body: some View {
        Section {
            ForEach(vehicle.budgetKinds, id: \.self) { kind in
                BudgetField(vehicle: vehicle, kind: kind, focusedField: focusedField)
            }
        } header: {
            Text(vehicle.name)
        } footer: {
            if showsExplanation {
                Text("Fuel fill-ups count toward the fuel budget and charges toward the charging budget. Services are not included. Leave a field blank for no budget.")
            }
        }
    }
}

/// One budget's field plus where this month stands against it. Commits
/// when the field loses focus or the page closes, not on every keystroke,
/// so iCloud doesn't see three saves while someone types "300".
private struct BudgetField: View {
    @ObservedObject var vehicle: Vehicle
    let kind: BudgetKind
    var focusedField: FocusState<String?>.Binding

    @State private var text = ""

    private var focusID: String { "\(vehicle.objectID.uriRepresentation().absoluteString)|\(kind.rawValue)" }
    private var isFocused: Bool { focusedField.wrappedValue == focusID }

    var body: some View {
        // Not FormTextField: that splits the row evenly and wrapped this
        // label onto two lines. The label takes its natural width first;
        // a short number needs little room on the right.
        HStack {
            label
                .layoutPriority(1)
            TextField("Optional", text: $text)
                .multilineTextAlignment(.trailing)
                .keyboardType(.decimalPad)
                .focused(focusedField, equals: focusID)
                .onSubmit(commit)
        }
        .onAppear(perform: load)
        .onChange(of: isFocused) { _, focused in
            if !focused { commit() }
        }
        .onDisappear(perform: commit)

        if let progress = vehicle.budgetProgress(for: kind) {
            HStack(alignment: .firstTextBaseline) {
                Text("This Month")
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(progress.summaryText(currencyCode: vehicle.currencyRaw))
                        .foregroundStyle(.secondary)
                    Text(progress.statusText(currencyCode: vehicle.currencyRaw))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(FuelBudgetCard.tint(for: progress.level))
                }
                .monospacedDigit()
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var label: Text {
        switch kind {
        case .fuel: return Text("Monthly Fuel Budget (\(vehicle.currency.rawValue))")
        case .charging: return Text("Monthly Charging Budget (\(vehicle.currency.rawValue))")
        }
    }

    private func load() {
        if let budget = vehicle.monthlyBudget(for: kind) {
            text = budget.formatted(.number.precision(.fractionLength(0...2)).grouping(.never))
        } else {
            text = ""
        }
    }

    private func commit() {
        guard let context = vehicle.managedObjectContext else { return }
        // Blank or zero clears the budget.
        let parsed: Double? = Double(text.replacingOccurrences(of: ",", with: ".").filter { !$0.isWhitespace })
            .flatMap { $0 > 0 ? $0 : nil }
        guard parsed != vehicle.monthlyBudget(for: kind) else { return }
        vehicle.setMonthlyBudget(parsed, for: kind)
        do {
            try context.save()
        } catch {
            context.rollback()
        }
        load()
    }
}
