//
//  StationPickerView.swift
//  Fuel Log Watch Watch App
//
//  Where a Quick Log happened. Stations come from the same records the iPhone
//  uses, matched by the same 150 m rule, so a stop logged on the watch lands
//  on the existing pin instead of a duplicate.
//

import SwiftUI
import CoreData
import CoreLocation
import MapKit
import FuelLogShared

/// The station a Quick Log will be saved with.
enum StationChoice: Equatable {
    case none
    case existing(NSManagedObjectID)
    /// A stop that isn't in the log yet, saved at these coordinates.
    case new(name: String, latitude: Double, longitude: Double)
}

enum WatchStations {
    /// Stations the vehicle can be related to: Core Data can't relate objects
    /// in different stores, so a shared vehicle only sees shared stations.
    static func candidates(for vehicle: Vehicle) -> [GasLocation] {
        guard let context = vehicle.managedObjectContext else { return [] }
        let request = NSFetchRequest<GasLocation>(entityName: "GasLocation")
        let all = (try? context.fetch(request)) ?? []
        let store = vehicle.objectID.persistentStore
        return all.filter { $0.objectID.persistentStore == store }
    }

    /// The remembered station within `GasLocation.samePlaceRadiusMetres`, if any.
    static func nearest(to location: CLLocation, in candidates: [GasLocation]) -> GasLocation? {
        nearby(location, in: candidates, within: GasLocation.samePlaceRadiusMetres).first?.station
    }

    /// Stations with coordinates within `radius`, nearest first.
    static func nearby(_ location: CLLocation, in candidates: [GasLocation], within radius: CLLocationDistance) -> [(station: GasLocation, distance: CLLocationDistance)] {
        candidates
            .filter(\.hasCoordinates)
            .map { ($0, location.distance(from: CLLocation(latitude: $0.latitude, longitude: $0.longitude))) }
            .filter { $0.1 <= radius }
            .sorted { $0.1 < $1.1 }
    }

    /// The vehicle's most recently used stations, newest first, without repeats.
    static func recent(for vehicle: Vehicle, limit: Int = 5) -> [GasLocation] {
        var seen = Set<NSManagedObjectID>()
        var result: [GasLocation] = []
        for fill in (vehicle.fillUps ?? []).sorted(by: { FillUp.isEarlier($1, $0) }) {
            guard let station = fill.location, !station.name.isEmpty, seen.insert(station.objectID).inserted else { continue }
            result.append(station)
            if result.count == limit { break }
        }
        return result
    }
}

struct StationPickerView: View {
    let vehicle: Vehicle
    let location: CLLocation?
    @Binding var choice: StationChoice

    @Environment(\.dismiss) private var dismiss
    @State private var newStopName = ""
    @State private var nearbyStations: [(station: GasLocation, distance: CLLocationDistance)] = []
    @State private var recentStations: [GasLocation] = []

    /// How far "Nearby" reaches. Wide enough to cover a highway exit.
    private static let nearbyRadius: CLLocationDistance = 3_000

    var body: some View {
        List {
            if !nearbyStations.isEmpty {
                Section("Nearby") {
                    ForEach(nearbyStations, id: \.station.objectID) { item in
                        stationButton(item.station, detail: distanceText(item.distance))
                    }
                }
            }
            if !recentStations.isEmpty {
                Section("Recent") {
                    ForEach(recentStations, id: \.objectID) { station in
                        stationButton(station, detail: nil)
                    }
                }
            }
            if let location {
                Section {
                    TextField("Name", text: $newStopName)
                    Button {
                        let name = newStopName.trimmingCharacters(in: .whitespacesAndNewlines)
                        choice = .new(name: name, latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)
                        dismiss()
                    } label: {
                        Label("Use This Spot", systemImage: "mappin.and.ellipse")
                    }
                } header: {
                    Text("New Stop Here")
                } footer: {
                    Text("Saves where you are now. You can rename it on iPhone.")
                }
            }
            Section {
                Button {
                    choice = .none
                    dismiss()
                } label: {
                    Label("No Location", systemImage: "location.slash")
                }
            }
        }
        .navigationTitle("Location")
        .task {
            let candidates = WatchStations.candidates(for: vehicle)
            if let location {
                nearbyStations = Array(WatchStations.nearby(location, in: candidates, within: Self.nearbyRadius).prefix(8))
            }
            let nearbyIDs = Set(nearbyStations.map(\.station.objectID))
            recentStations = WatchStations.recent(for: vehicle).filter { !nearbyIDs.contains($0.objectID) }
            if case .new(let name, _, _) = choice { newStopName = name }
            if newStopName.isEmpty, let location {
                newStopName = await Self.suggestedName(for: location) ?? ""
            }
        }
    }

    private func stationButton(_ station: GasLocation, detail: String?) -> some View {
        Button {
            choice = .existing(station.objectID)
            dismiss()
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(station.name.isEmpty ? String(localized: "Unnamed Stop") : station.name)
                        .lineLimit(2)
                    if let detail {
                        Text(detail)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                if choice == .existing(station.objectID) {
                    Image(systemName: "checkmark")
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                }
            }
        }
        .accessibilityAddTraits(choice == .existing(station.objectID) ? .isSelected : [])
    }

    private func distanceText(_ metres: CLLocationDistance) -> String {
        Measurement(value: metres, unit: UnitLength.meters)
            .formatted(.measurement(width: .abbreviated, usage: .road))
    }

    /// The place or street the watch is at, as a starting name for a new stop.
    private static func suggestedName(for location: CLLocation) async -> String? {
        guard let request = MKReverseGeocodingRequest(location: location),
              let item = try? await request.mapItems.first else { return nil }
        return item.name
    }
}
