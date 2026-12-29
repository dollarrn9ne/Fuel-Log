//
//  GarageSettingsView.swift
//  Fuel Log
//
//  Settings > Garage: every vehicle in one place, to add, edit, archive,
//  bring back or delete. The dashboard's vehicle menu only switches between
//  vehicles; everything that changes one lives here.
//

import SwiftUI
import CoreData
import FuelLogShared

struct GarageSettingsView: View {
    @Environment(\.managedObjectContext) private var modelContext
    @FetchRequest(sortDescriptors: [NSSortDescriptor(key: "name", ascending: true)])
    private var vehicles: FetchedResults<Vehicle>
    @AppStorage("lastSelectedVehicleID") private var lastSelectedVehicleID: String = ""

    /// Matches the photo column in `GarageVehicleLabel`.
    @ScaledMetric(relativeTo: .body) private var photoSide: CGFloat = 44

    @State private var showingAddVehicle = false
    @State private var vehicleToEdit: Vehicle?
    @State private var vehicleToDelete: Vehicle?

    private var activeVehicles: [Vehicle] { vehicles.filter { !$0.isArchived } }
    private var archivedVehicles: [Vehicle] { vehicles.filter(\.isArchived) }

    var body: some View {
        List {
            Section {
                ForEach(activeVehicles, id: \.objectID) { vehicle in
                    activeRow(vehicle)
                }
                Button { showingAddVehicle = true } label: {
                    // Same columns as the rows above, so the text lines up
                    // with the vehicle names.
                    HStack(spacing: 12) {
                        Image(systemName: "plus.circle")
                            .font(.title3)
                            .frame(width: photoSide)
                            .accessibilityHidden(true)
                        Text("Add Vehicle")
                    }
                }
            }

            if !archivedVehicles.isEmpty {
                Section {
                    ForEach(archivedVehicles, id: \.objectID) { vehicle in
                        archivedRow(vehicle)
                    }
                } header: {
                    Text("Archived Vehicles")
                } footer: {
                    Text("Archived vehicles keep their logs but don't show on the dashboard.")
                }
            }
        }
        .navigationTitle("Garage")
        .navigationBarTitleDisplayMode(.inline)
        // On the List, never on a Section or a row.
        .sheet(isPresented: $showingAddVehicle) { NavigationStack { AddVehicleView() }.roomySheetOnPad() }
        .sheet(item: $vehicleToEdit) { vehicle in NavigationStack { AddVehicleView(editingVehicle: vehicle) }.roomySheetOnPad() }
        .alert("Delete \(vehicleToDelete?.name ?? "")?", isPresented: Binding(
            get: { vehicleToDelete != nil },
            set: { if !$0 { vehicleToDelete = nil } }
        ), presenting: vehicleToDelete) { vehicle in
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) { delete(vehicle) }
        } message: { _ in
            Text("This will permanently delete this vehicle and all logs.")
        }
    }

    // MARK: Rows

    /// Tapping edits; the button at the end archives or deletes, so nothing
    /// depends on knowing to swipe (swiping works too).
    private func activeRow(_ vehicle: Vehicle) -> some View {
        HStack(spacing: 8) {
            Button { vehicleToEdit = vehicle } label: {
                GarageVehicleLabel(vehicle: vehicle)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Edit Vehicle")
            actionsMenu(for: vehicle) {
                Button { archive(vehicle) } label: { Label("Archive Vehicle", systemImage: "archivebox") }
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button { vehicleToDelete = vehicle } label: { Label("Delete Vehicle", systemImage: "trash") }.tint(.red)
            Button { archive(vehicle) } label: { Label("Archive Vehicle", systemImage: "archivebox") }.tint(.orange)
        }
    }

    /// Tapping shows the vehicle's logs, read-only.
    private func archivedRow(_ vehicle: Vehicle) -> some View {
        HStack(spacing: 8) {
            NavigationLink { ArchivedVehicleDetailView(vehicle: vehicle) } label: {
                GarageVehicleLabel(vehicle: vehicle)
            }
            // The row already ends in the actions button.
            .navigationLinkIndicatorVisibility(.hidden)
            actionsMenu(for: vehicle) {
                Button { unarchive(vehicle) } label: { Label("Unarchive", systemImage: "tray.and.arrow.up") }
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button { vehicleToDelete = vehicle } label: { Label("Delete Vehicle", systemImage: "trash") }.tint(.red)
            Button { unarchive(vehicle) } label: { Label("Unarchive", systemImage: "tray.and.arrow.up") }.tint(.blue)
        }
    }

    private func actionsMenu<Items: View>(for vehicle: Vehicle, @ViewBuilder items: () -> Items) -> some View {
        Menu {
            items()
            Section {
                Button(role: .destructive) { vehicleToDelete = vehicle } label: { Label("Delete Vehicle", systemImage: "trash") }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.title3)
                .foregroundStyle(Color.accentColor)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .macPlainMenuButton()
        .menuIndicator(.hidden)
        .accessibilityLabel(Text("Actions for \(vehicle.name)"))
    }

    // MARK: Actions

    private func archive(_ vehicle: Vehicle) {
        moveSelection(off: vehicle)
        vehicle.isArchived = true
        try? modelContext.save()
    }

    private func unarchive(_ vehicle: Vehicle) {
        vehicle.isArchived = false
        try? modelContext.save()
    }

    private func delete(_ vehicle: Vehicle) {
        let vehicleID = vehicle.id
        vehicleToDelete = nil
        moveSelection(off: vehicle)
        // One turn later, so the dashboard underneath has already moved to
        // another vehicle and never draws the deleted one.
        Task { @MainActor in
            modelContext.delete(vehicle)
            try? modelContext.save()
            SmartRemindersManager.shared.removeReminders(forVehicleID: vehicleID)
        }
    }

    /// If the dashboard is showing this vehicle, switches it to another one.
    private func moveSelection(off vehicle: Vehicle) {
        guard lastSelectedVehicleID == vehicle.id.uuidString || lastSelectedVehicleID.isEmpty,
              let next = activeVehicles.first(where: { $0.id != vehicle.id }) else { return }
        lastSelectedVehicleID = next.id.uuidString
    }
}

/// A vehicle's photo (or a car glyph), its name, and its year, make,
/// model and fuel type.
private struct GarageVehicleLabel: View {
    @ObservedObject var vehicle: Vehicle
    private var sharing: FamilySharing { .shared }
    @State private var thumbnail: UIImage?
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 44

    /// "2020 Toyota Prius · Gasoline", or just the fuel type.
    private var details: String {
        let car = [vehicle.year.map { String($0) } ?? "", vehicle.make, vehicle.model]
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        let fuel = [vehicle.fuelType.displayName, vehicle.secondFuel?.displayName].compactMap { $0 }.joined(separator: " + ")
        return [car, fuel].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let thumbnail {
                    Image(uiImage: thumbnail).resizable().scaledToFill()
                } else {
                    Image(systemName: vehicle.fuelType.canCharge ? "bolt.car.fill" : "car.fill")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(uiColor: .tertiarySystemFill))
                }
            }
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(verbatim: vehicle.name).font(.headline)
                    if sharing.isShared(vehicle) {
                        Image(systemName: "person.2.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel(sharing.ownerName(of: vehicle) == nil ? Text("Shared") : Text("Shared with you"))
                    }
                }
                Text(verbatim: details).font(.subheadline).foregroundStyle(.secondary)
                if let plate = vehicle.licensePlate, !plate.isEmpty {
                    Text(verbatim: plate).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        // Photos can be several megabytes; the row only needs a small copy.
        .task(id: vehicle.photoData) {
            guard let data = vehicle.photoData, let image = UIImage(data: data) else { thumbnail = nil; return }
            let scale = max(132 / max(image.size.width, 1), 132 / max(image.size.height, 1))
            thumbnail = await image.byPreparingThumbnail(ofSize: CGSize(width: image.size.width * scale, height: image.size.height * scale))
        }
    }
}
