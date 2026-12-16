//
//  FuelBudgetSettingsView.swift
//  Fuel Log
//
//  Settings > Fuel Budget: one monthly target per vehicle. Lives here rather
//  than in Edit Vehicle (requested directly) because a budget is something
//  you revisit, not part of what the car is. Every active vehicle gets its
//  own section so no picker is needed.
//

import SwiftUI
import CoreData
import FuelLogShared

struct FuelBudgetSettingsView: View {
    @FetchRequest(sortDescriptors: [NSSortDescriptor(key: "name", ascending: true)], predicate: NSPredicate(format: "isArchived == NO"))
    private var vehicles: FetchedResults<Vehicle>
    /// Which vehicle's field has the keyboard. Page-level so one Done
    /// button serves every section, rather than one per vehicle.
    @FocusState private var focusedVehicle: NSManagedObjectID?

    var body: some View {
        Form {
            if vehicles.isEmpty {
                Text("No vehicles yet. Add one from the dashboard first.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(vehicles.enumerated()), id: \.element.objectID) { index, vehicle in
                VehicleBudgetSection(vehicle: vehicle, showsExplanation: index == vehicles.count - 1, focusedVehicle: $focusedVehicle)
            }
        }
        .navigationTitle("Fuel Budget")
        .navigationBarTitleDisplayMode(.inline)
        // The decimal pad has no Return key, so this is how the keyboard goes away.
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { focusedVehicle = nil }
            }
        }
    }
}

/// The field for one vehicle plus where this month stands against it.
/// Commits when the field loses focus or the page closes, not on every
/// keystroke, so iCloud doesn't see three saves while someone types "300".
private struct VehicleBudgetSection: View {
    @ObservedObject var vehicle: Vehicle
    let showsExplanation: Bool
    var focusedVehicle: FocusState<NSManagedObjectID?>.Binding

    @State private var text = ""
    private var isFocused: Bool { focusedVehicle.wrappedValue == vehicle.objectID }

    var body: some View {
        Section {
            // Not FormTextField: that splits the row evenly and wrapped this
            // label onto two lines. The label takes its natural width first;
            // a short number needs little room on the right.
            HStack {
                Text("Monthly Fuel Budget (\(vehicle.currency.rawValue))")
                    .layoutPriority(1)
                TextField("Optional", text: $text)
                    .multilineTextAlignment(.trailing)
                    .keyboardType(.decimalPad)
                    .focused(focusedVehicle, equals: vehicle.objectID)
                    .onSubmit(commit)
            }
            if let progress = vehicle.budgetProgress() {
                HStack {
                    Text("This Month")
                    Spacer()
                    Text(progress.summaryText(currencyCode: vehicle.currencyRaw))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                .accessibilityElement(children: .combine)
                Text(progress.statusText(currencyCode: vehicle.currencyRaw))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(FuelBudgetCard.tint(for: progress.level))
                    .monospacedDigit()
            }
        } header: {
            Text(vehicle.name)
        } footer: {
            if showsExplanation {
                Text("Fuel and charging fill-ups count toward the budget. Services are not included. Leave the field blank for no budget.")
            }
        }
        .onAppear(perform: load)
        .onChange(of: isFocused) { _, focused in
            if !focused { commit() }
        }
        .onDisappear(perform: commit)
    }

    private func load() {
        if let budget = vehicle.monthlyBudget {
            text = budget.formatted(.number.precision(.fractionLength(0...2)).grouping(.never))
        } else {
            text = ""
        }
    }

    private func commit() {
        guard let context = vehicle.managedObjectContext else { return }
        // Blank or zero clears the budget, same as the old vehicle-form field did.
        let parsed: Double? = Double(text.replacingOccurrences(of: ",", with: ".").filter { !$0.isWhitespace })
            .flatMap { $0 > 0 ? $0 : nil }
        guard parsed != vehicle.monthlyBudget else { return }
        vehicle.monthlyBudget = parsed
        do {
            try context.save()
        } catch {
            context.rollback()
        }
        load()
    }
}

