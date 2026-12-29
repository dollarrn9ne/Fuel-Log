//
//  MaintenanceSchedulesView.swift
//  Fuel Log
//
//  Settings > Maintenance Schedules: the extra schedules (tyres, brakes,
//  inspections...) for every active vehicle, moved out of Edit Vehicle
//  (requested directly). The main oil-change / inspection interval is still
//  part of the vehicle form; it's shown here read-only for context.
//

import SwiftUI
import CoreData
import FuelLogShared

struct MaintenanceSchedulesView: View {
    @FetchRequest(sortDescriptors: [NSSortDescriptor(key: "name", ascending: true)], predicate: NSPredicate(format: "isArchived == NO"))
    private var vehicles: FetchedResults<Vehicle>
    @State private var editing: ScheduleEdit?

    /// Which vehicle's schedule the sheet is editing; nil schedule = adding.
    private struct ScheduleEdit: Identifiable {
        let vehicle: Vehicle
        let schedule: MaintenanceSchedule?
        var id: String { "\(vehicle.objectID.uriRepresentation().absoluteString)|\(schedule?.id.uuidString ?? "new")" }
    }

    var body: some View {
        List {
            if vehicles.isEmpty {
                Text("No vehicles yet. Add one from the dashboard first.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(vehicles.enumerated()), id: \.element.objectID) { index, vehicle in
                VehicleSchedulesSection(vehicle: vehicle, showsExplanation: index == vehicles.count - 1) { schedule in
                    editing = ScheduleEdit(vehicle: vehicle, schedule: schedule)
                }
            }
        }
        .navigationTitle("Maintenance Schedules")
        .navigationBarTitleDisplayMode(.inline)
        // On the List, never on a Section: a sheet attached to a Section
        // doesn't present reliably (see the family-sharing lessons).
        .sheet(item: $editing) { edit in
            MaintenanceScheduleEditor(schedule: edit.schedule, odometerUnit: edit.vehicle.odometerUnit) { updated in
                Self.upsert(updated, on: edit.vehicle)
            }
        }
    }

    static func upsert(_ schedule: MaintenanceSchedule, on vehicle: Vehicle) {
        var extras = vehicle.extraMaintenanceSchedules
        if let index = extras.firstIndex(where: { $0.id == schedule.id }) {
            extras[index] = schedule
        } else {
            extras.append(schedule)
        }
        write(extras, to: vehicle)
    }

    static func write(_ extras: [MaintenanceSchedule], to vehicle: Vehicle) {
        guard let context = vehicle.managedObjectContext else { return }
        vehicle.extraMaintenanceSchedules = extras
        do {
            try context.save()
        } catch {
            context.rollback()
            return
        }
        if UserDefaults.standard.bool(forKey: "smartRemindersEnabled") {
            SmartRemindersManager.shared.updateReminders(for: vehicle)
        }
    }
}

/// One vehicle: its main interval for reference, then the extra schedules
/// with add and swipe-to-delete. Observes the vehicle so a save redraws it.
private struct VehicleSchedulesSection: View {
    @ObservedObject var vehicle: Vehicle
    let showsExplanation: Bool
    let onEdit: (MaintenanceSchedule?) -> Void

    var body: some View {
        let primary = vehicle.primaryMaintenanceSchedule
        let extras = vehicle.extraMaintenanceSchedules
        Section {
            scheduleRow(primary, enabled: primary.distanceInterval != nil || primary.monthInterval != nil)
                .foregroundStyle(.secondary)
                .accessibilityElement(children: .combine)
            ForEach(extras) { schedule in
                Button { onEdit(schedule) } label: {
                    HStack {
                        scheduleRow(schedule, enabled: schedule.isEnabled)
                        Spacer()
                        Image(systemName: "chevron.forward")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                }
                .foregroundStyle(.primary)
                .accessibilityHint("Edits this schedule")
                .macContextMenu {
                    Button(role: .destructive) {
                        MaintenanceSchedulesView.write(extras.filter { $0.id != schedule.id }, to: vehicle)
                    } label: { Label("Delete", systemImage: "trash") }
                }
            }
            .onDelete { offsets in
                var remaining = extras
                remaining.remove(atOffsets: offsets)
                MaintenanceSchedulesView.write(remaining, to: vehicle)
            }
            // With the schedules rather than in Settings on its own: a tire
            // rotation and the set it is for belong together.
            NavigationLink { TireSetsView(vehicle: vehicle) } label: {
                HStack {
                    Image(systemName: ServiceType.tires.icon)
                        .foregroundStyle(ServiceType.tires.color)
                        .frame(width: 24)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Tire Sets")
                        if let set = vehicle.mountedTireSet {
                            Text(verbatim: "\(set.title) · \(vehicle.odometerUnit.text(for: set.distance))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Button { onEdit(nil) } label: { Label("Add Schedule", systemImage: "plus.circle") }
        } header: {
            Text(vehicle.name)
        } footer: {
            if showsExplanation {
                Text("The main interval is set in Edit Vehicle. Each schedule resets when you log a service of its type, and the dashboard flags whichever comes due first.")
            }
        }
    }

    private func scheduleRow(_ schedule: MaintenanceSchedule, enabled: Bool) -> some View {
        HStack {
            Image(systemName: schedule.serviceType.icon)
                .foregroundStyle(schedule.serviceType.color)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(schedule.name)
                Text(enabled ? schedule.intervalDescription(odometerUnit: vehicle.odometerUnit) : String(localized: "Off"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

