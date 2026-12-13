//
//  WatchRootView.swift
//  Fuel Log Watch Watch App
//

import SwiftUI
import CoreData
import CloudKit
import FuelLogShared

/// Picks the vehicle to show and hosts the Glance. The watch keeps its own
/// selection; the phone's lives in an app group the watch can't reach.
struct WatchRootView: View {
    @FetchRequest(
        sortDescriptors: [NSSortDescriptor(key: "name", ascending: true)],
        predicate: NSPredicate(format: "isArchived == NO")
    ) private var vehicles: FetchedResults<Vehicle>

    @AppStorage(ComplicationSnapshotWriter.selectedVehicleKey) private var selectedVehicleID = ""
    @Environment(\.managedObjectContext) private var context
    @State private var showsVehiclePicker = false
    @State private var iCloudStatus: CKAccountStatus?

    private var currentVehicle: Vehicle? {
        vehicles.first { $0.id.uuidString == selectedVehicleID } ?? vehicles.first
    }

    var body: some View {
        NavigationStack {
            Group {
                if let vehicle = currentVehicle {
                    VehicleGlanceView(
                        vehicle: vehicle,
                        onSwitchVehicle: vehicles.count > 1 ? { showsVehiclePicker = true } : nil
                    )
                    .id(vehicle.objectID)
                } else if iCloudStatus == .noAccount {
                    ContentUnavailableView(
                        "iCloud Needed",
                        systemImage: "icloud.slash",
                        description: Text("Fuel Log on Apple Watch reads your logs from iCloud. Sign in to iCloud on your iPhone, then open Fuel Log again.")
                    )
                } else {
                    ContentUnavailableView(
                        "No Vehicles Yet",
                        systemImage: "car",
                        description: Text("Add a vehicle in Fuel Log on your iPhone. It appears here once iCloud syncs.")
                    )
                }
            }
            .task {
                // Refresh the complications now and whenever the store saves,
                // locally or from an iCloud import.
                ComplicationSnapshotWriter.update(from: context)
                for await _ in NotificationCenter.default.notifications(named: .NSManagedObjectContextDidSave) {
                    try? await Task.sleep(for: .milliseconds(500))
                    ComplicationSnapshotWriter.update(from: context)
                }
            }
            .onChange(of: selectedVehicleID) {
                ComplicationSnapshotWriter.update(from: context)
            }
            .task {
                iCloudStatus = try? await CKContainer(identifier: SharedLogging.cloudKitContainerIdentifier).accountStatus()
            }
            .sheet(isPresented: $showsVehiclePicker) {
                VehiclePickerView(
                    vehicles: Array(vehicles),
                    selectedID: currentVehicle?.id
                ) { vehicle in
                    selectedVehicleID = vehicle.id.uuidString
                    showsVehiclePicker = false
                }
            }
        }
    }
}

private struct VehiclePickerView: View {
    let vehicles: [Vehicle]
    let selectedID: UUID?
    let onSelect: (Vehicle) -> Void

    var body: some View {
        NavigationStack {
            List(vehicles, id: \.objectID) { vehicle in
                Button {
                    onSelect(vehicle)
                } label: {
                    HStack {
                        Image(systemName: vehicle.fuelType == .electric ? "bolt.car.fill" : "car.fill")
                            .foregroundStyle(.tint)
                            .accessibilityHidden(true)
                        Text(vehicle.name)
                            .lineLimit(2)
                        Spacer(minLength: 0)
                        if vehicle.id == selectedID {
                            Image(systemName: "checkmark")
                                .foregroundStyle(.tint)
                                .accessibilityHidden(true)
                        }
                    }
                }
                .accessibilityAddTraits(vehicle.id == selectedID ? .isSelected : [])
            }
            .navigationTitle("Vehicles")
        }
    }
}
