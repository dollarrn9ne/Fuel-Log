//
//  TireSetsView.swift
//  Fuel Log
//
//  Settings > Tires: each car's sets, which one is on it, and how far each
//  has gone. Swapping a set records the odometer, so the distance adds up by
//  itself.
//

import SwiftUI
import CoreData
import FuelLogShared

struct TireSetsView: View {
    @FetchRequest(sortDescriptors: [NSSortDescriptor(key: "name", ascending: true)], predicate: NSPredicate(format: "isArchived == NO"))
    private var vehicles: FetchedResults<Vehicle>
    @State private var editing: TireSetEdit?
    @State private var swapping: Vehicle?

    /// nil set = adding.
    private struct TireSetEdit: Identifiable {
        let vehicle: Vehicle
        let set: VehicleTireSet?
        var id: String { "\(vehicle.objectID.uriRepresentation().absoluteString)|\(set?.objectID.uriRepresentation().absoluteString ?? "new")" }
    }

    var body: some View {
        List {
            if vehicles.isEmpty {
                Text("No vehicles yet. Add one from the dashboard first.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            ForEach(vehicles, id: \.objectID) { vehicle in
                TireSetsSection(vehicle: vehicle, onEdit: { editing = TireSetEdit(vehicle: vehicle, set: $0) }, onSwap: { swapping = vehicle })
            }
        }
        .navigationTitle("Tires")
        .navigationBarTitleDisplayMode(.inline)
        // On the List, never on a Section.
        .sheet(item: $editing) { edit in TireSetEditor(vehicle: edit.vehicle, tireSet: edit.set) }
        .sheet(item: $swapping) { vehicle in TireSwapView(vehicle: vehicle) }
    }
}

private struct TireSetsSection: View {
    @ObservedObject var vehicle: Vehicle
    let onEdit: (VehicleTireSet?) -> Void
    let onSwap: () -> Void

    var body: some View {
        // The set on the car first, retired ones last.
        let sets = (vehicle.tireSets ?? []).sorted {
            ($0.isMounted ? 0 : 1, $0.isRetired ? 1 : 0, $0.title) < ($1.isMounted ? 0 : 1, $1.isRetired ? 1 : 0, $1.title)
        }
        Section {
            ForEach(sets, id: \.objectID) { set in
                Button { onEdit(set) } label: { TireSetRow(tireSet: set, unit: vehicle.odometerUnit) }
                    .foregroundStyle(.primary)
                    .accessibilityHint("Edits this set")
            }
            if !sets.isEmpty {
                Button { onSwap() } label: { Label("Swap Tires", systemImage: "arrow.left.arrow.right") }
            }
            Button { onEdit(nil) } label: { Label("Add Tire Set", systemImage: "plus.circle") }
        } header: {
            Text(vehicle.name)
        }
    }
}

private struct TireSetRow: View {
    @ObservedObject var tireSet: VehicleTireSet
    let unit: OdometerUnit
    @ScaledMetric(relativeTo: .body) private var iconWidth: CGFloat = 26
    @Environment(\.dynamicTypeSize) private var typeSize

    private var distance: some View {
        Text(unit.text(for: tireSet.distance))
            .foregroundStyle(.secondary)
            .monospacedDigit()
    }

    private var status: String {
        if let mount = tireSet.currentMount {
            return String(localized: "On since \(mount.mountedOn.formatted(date: .abbreviated, time: .omitted))")
        }
        return tireSet.isRetired ? String(localized: "Retired") : String(localized: "In storage")
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: tireSet.kind.icon)
                .foregroundStyle(tireSet.isMounted ? Color.accentColor : .secondary)
                .frame(width: iconWidth)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(tireSet.title)
                Text(status).font(.caption).foregroundStyle(.secondary)
                if typeSize.isAccessibilitySize { distance }
            }
            Spacer(minLength: 0)
            if !typeSize.isAccessibilitySize { distance.fixedSize() }
            Image(systemName: "chevron.forward")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Swap

/// Which set goes on, when, and at what reading.
private struct TireSwapView: View {
    @Environment(\.dismiss) private var dismiss
    let vehicle: Vehicle
    @State private var chosenID: UUID?
    @State private var date: Date = .now
    @State private var odometerText: String

    init(vehicle: Vehicle) {
        self.vehicle = vehicle
        _odometerText = State(initialValue: vehicle.dashboardOdometer(vehicle.lastOdometer, on: .now)?.odometerString ?? "")
        _chosenID = State(initialValue: Self.candidates(for: vehicle).first?.id)
    }

    private static func candidates(for vehicle: Vehicle) -> [VehicleTireSet] {
        (vehicle.tireSets ?? []).filter { !$0.isMounted && !$0.isRetired }.sorted { $0.title < $1.title }
    }

    private var odometer: Double? { vehicle.totalOdometer(Double(odometerText.odometerNormalized), on: date) }
    /// Nothing to do when no set is on the car and none was picked.
    private var canSave: Bool { odometer != nil && (chosenID != nil || vehicle.mountedTireSet != nil) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if let mounted = vehicle.mountedTireSet {
                        LabeledContent("Take Off", value: mounted.title)
                    }
                    Picker("Put On", selection: $chosenID) {
                        Text("None").tag(nil as UUID?)
                        ForEach(Self.candidates(for: vehicle), id: \.id) { Text($0.title).tag($0.id as UUID?) }
                    }
                }
                Section {
                    DatePicker("Date", selection: $date, in: ...Date.now, displayedComponents: .date)
                    FormTextField(title: "Odometer (\(vehicle.odometerUnit.displayName))", placeholder: "0", text: $odometerText, keyboardType: .decimalPad)
                } footer: {
                    Text("Each set's distance is counted between swaps.")
                }
            }
            .formTitle(Text("Swap Tires"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.disabled(!canSave) }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        guard let odometer, let context = vehicle.managedObjectContext else { return }
        vehicle.swapTires(to: (vehicle.tireSets ?? []).first { $0.id == chosenID }, on: date, odometer: odometer)
        do { try context.save() } catch { context.rollback() }
        dismiss()
    }
}

// MARK: - Editor

private struct TireSetEditor: View {
    @Environment(\.dismiss) private var dismiss
    let vehicle: Vehicle
    let tireSet: VehicleTireSet?

    @State private var kind: TireKind
    @State private var name: String
    @State private var size: String
    @State private var earlierText: String
    @State private var hasPurchaseDate: Bool
    @State private var purchaseDate: Date
    @State private var notes: String
    @State private var isRetired: Bool
    @State private var isOnCar = false
    @State private var confirmingDelete = false

    init(vehicle: Vehicle, tireSet: VehicleTireSet?) {
        self.vehicle = vehicle
        self.tireSet = tireSet
        _kind = State(initialValue: tireSet?.kind ?? .summer)
        _name = State(initialValue: tireSet?.name ?? "")
        _size = State(initialValue: tireSet?.size ?? "")
        _earlierText = State(initialValue: tireSet.flatMap { $0.earlierDistance > 0 ? $0.earlierDistance.odometerString : nil } ?? "")
        _hasPurchaseDate = State(initialValue: tireSet?.purchaseDate != nil)
        _purchaseDate = State(initialValue: tireSet?.purchaseDate ?? .now)
        _notes = State(initialValue: tireSet?.notes ?? "")
        _isRetired = State(initialValue: tireSet?.isRetired ?? false)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Type", selection: $kind) {
                        ForEach(TireKind.allCases) { kind in Label(kind.displayName, systemImage: kind.icon).tag(kind) }
                    }
                    TextField("Name", text: $name, prompt: Text(kind.displayName))
                        .textInputAutocapitalization(.words)
                    FormTextField(title: "Size", placeholder: "e.g., 205/55 R16", text: $size)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                    Toggle("Purchase Date", isOn: $hasPurchaseDate)
                    if hasPurchaseDate { DatePicker("Bought On", selection: $purchaseDate, in: ...Date.now, displayedComponents: .date) }
                }
                Section {
                    // A new set on a car with nothing mounted is usually the
                    // one already on it.
                    if tireSet == nil, vehicle.mountedTireSet == nil, vehicle.lastOdometer != nil {
                        Toggle("On the Car Now", isOn: $isOnCar)
                    }
                    FormTextField(title: "Already Driven (\(vehicle.odometerUnit.displayName))", placeholder: "0", text: $earlierText, keyboardType: .decimalPad)
                } footer: {
                    Text("For tires that weren't new when you added them here.")
                }
                if let tireSet, !tireSet.mounts.isEmpty { history(tireSet) }
                Section("Notes") { TextField("Notes", text: $notes, axis: .vertical).lineLimit(3...6) }
                if let tireSet {
                    if !tireSet.isMounted {
                        Section {
                            Toggle("Retired", isOn: $isRetired)
                        } footer: {
                            Text("Worn out or sold. It keeps its history but isn't offered for a swap.")
                        }
                    }
                    Section {
                        Button("Delete Tire Set", role: .destructive) { confirmingDelete = true }
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            .formTitle(tireSet == nil ? Text("New Tire Set") : Text("Edit Tire Set"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() } }
            }
            .confirmationDialog("Delete this tire set?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete Tire Set", role: .destructive) {
                    if let tireSet { vehicle.managedObjectContext?.delete(tireSet); commit() }
                    dismiss()
                }
            } message: {
                Text("Its distance and swap history go with it.")
            }
        }
        .onAppear { if tireSet == nil { isOnCar = vehicle.mountedTireSet == nil && vehicle.lastOdometer != nil } }
    }

    private func history(_ tireSet: VehicleTireSet) -> some View {
        Section("On the Car") {
            ForEach(Array(tireSet.mounts.reversed().enumerated()), id: \.offset) { _, mount in
                let from = mount.mountedOn.formatted(date: .abbreviated, time: .omitted)
                let to = mount.removedOn?.formatted(date: .abbreviated, time: .omitted) ?? String(localized: "now")
                let end = mount.removedAt ?? vehicle.lastOdometer ?? mount.mountedAt
                LabeledContent {
                    Text(vehicle.odometerUnit.text(for: max(0, end - mount.mountedAt))).monospacedDigit()
                } label: {
                    Text(verbatim: "\(from) – \(to)")
                }
            }
        }
    }

    private func save() {
        guard let context = vehicle.managedObjectContext else { dismiss(); return }
        let target: VehicleTireSet
        if let tireSet { target = tireSet } else {
            target = VehicleTireSet(kind: kind, vehicle: vehicle)
            context.insert(target, alongside: vehicle)
        }
        target.kind = kind
        target.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        target.size = size.trimmingCharacters(in: .whitespacesAndNewlines)
        target.earlierDistance = Double(earlierText.odometerNormalized) ?? 0
        target.purchaseDate = hasPurchaseDate ? purchaseDate : nil
        target.notes = notes
        target.isRetired = isRetired
        if tireSet == nil, isOnCar, let odometer = vehicle.lastOdometer {
            vehicle.swapTires(to: target, on: .now, odometer: odometer)
        }
        commit()
        dismiss()
    }

    private func commit() {
        guard let context = vehicle.managedObjectContext else { return }
        do { try context.save() } catch { context.rollback() }
    }
}
