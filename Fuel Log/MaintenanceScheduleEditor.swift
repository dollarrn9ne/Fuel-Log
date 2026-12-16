//
//  MaintenanceScheduleEditor.swift
//  Fuel Log
//
//  Add or edit one extra maintenance schedule (tyres, brakes, inspection...)
//  from Settings > Maintenance Schedules. The main oil-change / inspection
//  interval stays on the vehicle form itself.
//

import SwiftUI
import FuelLogShared

struct MaintenanceScheduleEditor: View {
    @Environment(\.dismiss) private var dismiss

    let odometerUnit: OdometerUnit
    let onSave: (MaintenanceSchedule) -> Void

    private let id: UUID
    private let isNew: Bool
    @State private var name: String
    @State private var serviceType: ServiceType
    @State private var distanceStr: String
    @State private var monthsStr: String
    @State private var isEnabled: Bool

    /// Service types a schedule can follow. Consumables (AdBlue, spare fuel,
    /// fluids, spare parts) have their own tracking or none, so they're out.
    static let schedulableTypes: [ServiceType] = [.tires, .brakes, .battery, .general, .oilChange]

    init(schedule: MaintenanceSchedule?, odometerUnit: OdometerUnit, onSave: @escaping (MaintenanceSchedule) -> Void) {
        self.odometerUnit = odometerUnit
        self.onSave = onSave
        self.isNew = schedule == nil
        let base = schedule ?? MaintenanceSchedule(name: ServiceType.tires.rawValue, serviceType: .tires, distanceInterval: odometerUnit == .miles ? 30_000 : 50_000, monthInterval: 36)
        id = base.id
        _name = State(initialValue: base.name)
        _serviceType = State(initialValue: base.serviceType)
        _distanceStr = State(initialValue: base.distanceInterval.map { $0.formatted(.number.precision(.fractionLength(0)).grouping(.never)) } ?? "")
        _monthsStr = State(initialValue: base.monthInterval.map(String.init) ?? "")
        _isEnabled = State(initialValue: base.isEnabled)
    }

    private var distance: Double? {
        let value = Double(distanceStr.replacingOccurrences(of: ",", with: "")) ?? 0
        return value > 0 ? value : nil
    }
    private var months: Int? {
        let value = Int(monthsStr) ?? 0
        return value > 0 ? value : nil
    }
    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (distance != nil || months != nil)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                        .textInputAutocapitalization(.words)
                    Picker("Resets When Logging", selection: $serviceType) {
                        ForEach(Self.schedulableTypes) { type in
                            Label(type.displayName, systemImage: type.icon).tag(type)
                        }
                    }
                    .onChange(of: serviceType) { old, new in
                        // Follow the type while the name is still the default.
                        if name == old.rawValue || name.isEmpty { name = new.rawValue }
                    }
                } footer: {
                    Text("Logging a service of this type starts the interval over.")
                }
                Section {
                    FormTextField(title: "Every (\(odometerUnit.displayName.lowercased()))", placeholder: "e.g., 30000", text: $distanceStr, keyboardType: .numberPad)
                    FormTextField(title: "Every (months)", placeholder: "e.g., 36", text: $monthsStr, keyboardType: .numberPad)
                } header: {
                    Text("Interval")
                } footer: {
                    Text("Whichever comes first. Leave one blank to use only the other.")
                }
                if !isNew {
                    Section {
                        Toggle("Enabled", isOn: $isEnabled)
                    } footer: {
                        Text("Turn a schedule off to keep it without being reminded.")
                    }
                }
            }
            .navigationTitle(isNew ? Text("New Schedule") : Text("Edit Schedule"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(MaintenanceSchedule(id: id, name: name.trimmingCharacters(in: .whitespacesAndNewlines), serviceType: serviceType, distanceInterval: distance, monthInterval: months, isEnabled: isEnabled))
                        dismiss()
                    }
                    .disabled(!canSave)
                }
            }
        }
    }
}
