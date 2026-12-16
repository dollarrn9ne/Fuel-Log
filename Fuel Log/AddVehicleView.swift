// xcode: set sdk=iOS

//
//  AddVehicleView.swift
//  Fuel Log
//
//  Created by Denis Yeremuk on 3/12/26.
//

import SwiftUI
import CoreData
import Charts
import CoreLocation
import MapKit
import PhotosUI
import StoreKit
import UniformTypeIdentifiers
import Combine
#if canImport(UIKit)
import UIKit
#endif
import UserNotifications
@preconcurrency import Vision
import VisionKit
import AppIntents
import LocalAuthentication
import FuelLogShared

// MARK: - App Forms

// MARK: - Location Suggestion
struct LocationSuggestion: Hashable {
    let name: String
    let latitude: Double
    let longitude: Double
    let isNearby: Bool
}

extension LocationSuggestion {
    /// The suggestion row under the Location field, shared by the fuel and
    /// service forms. Saved places first, then Maps results.
    ///
    /// Saved places are merged by name (case- and whitespace-insensitive -
    /// imports and hand entry left the same station saved more than once,
    /// which showed as repeated capsules), keeping the copy nearest the user
    /// or, without a fix, the most recently used. They're then ranked by
    /// distance from the user so the nearest saved station leads the row;
    /// before a fix arrives, or for places saved without a pin, by how
    /// recently they were used. The old row listed them in storage order and
    /// cut off after 15, so a station 100 m away could be absent while one
    /// 1,500 km away showed (user report).
    static func ranked(saved: [GasLocation], nearby: [LocationSuggestion], query: String, userLocation: CLLocation?, limit: Int = 15) -> [LocationSuggestion] {
        let lowerQuery = query.localizedLowercase
        func key(_ name: String) -> String {
            name.localizedLowercase.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }
        func distance(_ place: GasLocation) -> Double? {
            guard place.hasCoordinates, let userLocation else { return nil }
            return CLLocation(latitude: place.latitude, longitude: place.longitude).distance(from: userLocation)
        }
        func lastUsed(_ place: GasLocation) -> Date {
            let dates = (place.fillUps ?? []).map(\.date) + (place.services ?? []).map(\.date)
            return dates.max() ?? .distantPast
        }

        // Merge duplicates by name.
        var best: [String: GasLocation] = [:]
        var order: [String] = []
        for place in saved {
            let trimmed = place.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, lowerQuery.isEmpty || trimmed.localizedLowercase.contains(lowerQuery) else { continue }
            let k = key(trimmed)
            guard let current = best[k] else { best[k] = place; order.append(k); continue }
            let better: Bool
            switch (distance(place), distance(current)) {
            case let (new?, old?): better = new < old
            case (.some, .none): better = true
            case (.none, .some): better = false
            case (.none, .none): better = lastUsed(place) > lastUsed(current)
            }
            if better { best[k] = place }
        }
        let places = order.compactMap { best[$0] }

        // Rank: by distance when we can, nearest first; the rest by recency.
        let located = places.filter { distance($0) != nil }.sorted { distance($0)! < distance($1)! }
        let unlocated = places.filter { distance($0) == nil }.sorted { lastUsed($0) > lastUsed($1) }
        var suggestions = (located + unlocated).map {
            LocationSuggestion(name: $0.name.trimmingCharacters(in: .whitespacesAndNewlines), latitude: $0.latitude, longitude: $0.longitude, isNearby: false)
        }

        // Maps results after, skipping anything already there by name.
        var seen = Set(suggestions.map { key($0.name) })
        for item in nearby where lowerQuery.isEmpty || item.name.localizedLowercase.contains(lowerQuery) {
            let k = key(item.name)
            if seen.insert(k).inserted { suggestions.append(item) }
        }

        // What's typed exactly already is no suggestion.
        if !lowerQuery.isEmpty { suggestions.removeAll { key($0.name) == key(lowerQuery) } }
        return Array(suggestions.prefix(limit))
    }
}

@MainActor
struct AddVehicleView: View {
    @Environment(\.managedObjectContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    var editingVehicle: Vehicle?
    
    @State private var selectedPhotoItem: PhotosPickerItem? = nil
    @State private var photoData: Data? = nil
    
    @State private var name: String = ""
    @State private var make: String = ""
    @State private var model: String = ""
    @State private var yearStr: String = ""
    @State private var fuelType: FuelType = .gas
    @State private var defaultGrade: FuelGrade? = .regular
    @State private var customGradeLabel: String = ""
    @State private var odometerUnit: OdometerUnit = .miles
    @State private var fuelUnit: FuelUnit = .gallons
    @State private var efficiencyUnit: EfficiencyUnit = .mpgUS
    @State private var currency: Currency = .usd
    @State private var tankCapacityStr: String = ""
    @State private var batteryCapacityStr: String = ""
    @State private var usesAdBlue: Bool = false
    @State private var vin: String = ""
    @State private var adBlueCapacityStr: String = ""
    @State private var monthlyBudgetStr: String = ""
    @State private var maintenanceIntervalStr: String = "5000"
    @State private var maintenanceIntervalMonthsStr: String = "6"
    /// Extra schedules beyond the main one (see Vehicle.extraMaintenanceSchedules).
    @State private var extraSchedules: [MaintenanceSchedule] = []
    @State private var editingSchedule: MaintenanceSchedule?
    @State private var addingSchedule = false
    /// The dashboard shows whichever vehicle this names (see
    /// ContentView.selectedVehicle). A newly added vehicle takes it over so the
    /// user lands on the car they just created, not the one they were on.
    @AppStorage("lastSelectedVehicleID") private var lastSelectedVehicleID: String = ""
    /// See ServiceLogging - the maintenance interval fields hide with it.
    /// The stored values are untouched either way.
    @AppStorage(ServiceLogging.storageKey) private var serviceLoggingEnabled: Bool = true

    var body: some View {
        Form {
            VStack {
                let currentPhotoData = photoData
                PhotosPicker(selection: $selectedPhotoItem, matching: .images, photoLibrary: .shared()) {
                    if let photoData = currentPhotoData, let uiImage = UIImage(data: photoData) {
                        Image(uiImage: uiImage)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 90, height: 120)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    } else {
                        VStack(spacing: 8) {
                            Image(systemName: "person.crop.rectangle.badge.plus")
                                .font(.title)
                            Text("Passport Photo")
                                .font(.caption.weight(.bold))
                        }
                        .foregroundColor(.secondary)
                        .frame(width: 90, height: 120)
                        .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
                .onChange(of: selectedPhotoItem) { _, newItem in
                    Task {
                        if let data = try? await newItem?.loadTransferable(type: Data.self) {
                            await MainActor.run { photoData = data }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
            .padding(.vertical, 8)
            
            Section("Basic Information") {
                FormTextField(title: "VIN", placeholder: "17 characters (optional)", text: $vin)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                FormTextField(title: "Name", placeholder: "e.g., My Daily", text: $name)
                FormTextField(title: "Make", placeholder: "e.g., Honda", text: $make)
                FormTextField(title: "Model", placeholder: "e.g., Civic", text: $model)
                FormTextField(title: "Year", placeholder: "e.g., 2018", text: $yearStr, keyboardType: .numberPad)
                Picker("Fuel Type", selection: $fuelType) { ForEach(FuelType.allCases) { t in Text(t.displayName).tag(t) } }
            }
            Section("Settings & Units") {
                Picker("Currency", selection: $currency) { ForEach(Currency.allCases) { c in Text(c.rawValue).tag(c) } }
                // Fuel and charging only; services are not part of the budget.
                FormTextField(title: "Monthly Fuel Budget (\(currency.rawValue))", placeholder: "Optional", text: $monthlyBudgetStr, keyboardType: .decimalPad)
                Picker("Distance", selection: $odometerUnit) { ForEach(OdometerUnit.allCases) { u in Text(u.displayName).tag(u) } }
                Picker("Fuel / Energy", selection: $fuelUnit) { ForEach(FuelUnit.allCases) { u in Text(u.displayName).tag(u) } }
                // Vehicles that always take the same fuel set it once here
                // instead of on every fill-up. Flex-fuel is excluded on purpose:
                // choosing per fill-up is the whole point for those.
                if fuelType == .gas || fuelType == .plugInHybrid {
                    Picker("Fuel Grade", selection: $defaultGrade) {
                        ForEach(fuelType.availableGrades) { grade in
                            Text(grade.displayName).tag(grade as FuelGrade?)
                        }
                    }
                    if defaultGrade == .other {
                        FormTextField(title: "Grade Name", placeholder: "e.g. Race Fuel", text: $customGradeLabel)
                    }
                }
                FormTextField(title: "Capacity (\(fuelUnit.displayName))", placeholder: "e.g., 14.5", text: $tankCapacityStr, keyboardType: .decimalPad)
                if fuelType == .plugInHybrid {
                    FormTextField(title: "Capacity (kWh)", placeholder: "e.g., 8.8", text: $batteryCapacityStr, keyboardType: .decimalPad)
                }
                // Per vehicle, not automatic for every diesel: older ones have no SCR system.
                if fuelType == .diesel {
                    Toggle("Uses \(AdBlueNaming.name)", isOn: $usesAdBlue)
                    if usesAdBlue {
                        FormTextField(title: "\(AdBlueNaming.name) Tank (\(fuelUnit == .gallons ? String(localized: "gal") : String(localized: "L")))", placeholder: fuelUnit == .gallons ? "e.g., 5" : "e.g., 12", text: $adBlueCapacityStr, keyboardType: .decimalPad)
                    }
                }
                Picker("Efficiency", selection: $efficiencyUnit) { ForEach(EfficiencyUnit.allCases) { u in Text(u.displayName).tag(u) } }
                if serviceLoggingEnabled {
                    // Short unit so the label stays on one line next to the field.
                    let distUnitShort = odometerUnit == .miles ? String(localized: "mi") : String(localized: "km")
                    if fuelType == .electric {
                        FormTextField(title: "Inspection Every (\(distUnitShort))", placeholder: "e.g., 5000", text: $maintenanceIntervalStr, keyboardType: .numberPad)
                        FormTextField(title: "Inspection Every (months)", placeholder: "e.g., 6", text: $maintenanceIntervalMonthsStr, keyboardType: .numberPad)
                    } else {
                        FormTextField(title: "Oil Change Every (\(distUnitShort))", placeholder: "e.g., 5000", text: $maintenanceIntervalStr, keyboardType: .numberPad)
                        FormTextField(title: "Oil Change Every (months)", placeholder: "e.g., 6", text: $maintenanceIntervalMonthsStr, keyboardType: .numberPad)
                    }
                }
            }
            if serviceLoggingEnabled {
                Section {
                    ForEach(extraSchedules) { schedule in
                        Button { editingSchedule = schedule } label: {
                            HStack {
                                Image(systemName: schedule.serviceType.icon)
                                    .foregroundStyle(schedule.serviceType.color)
                                    .frame(width: 24)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(schedule.name).foregroundStyle(schedule.isEnabled ? .primary : .secondary)
                                    Text(schedule.isEnabled ? schedule.intervalDescription(odometerUnit: odometerUnit) : String(localized: "Off"))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
                            }
                        }
                        .accessibilityHint("Edits this schedule")
                    }
                    .onDelete { extraSchedules.remove(atOffsets: $0) }
                    Button { addingSchedule = true } label: { Label("Add Schedule", systemImage: "plus.circle") }
                } header: {
                    Text("More Schedules")
                } footer: {
                    Text("Tires, brakes, inspections and the like, alongside the main interval above. Each schedule resets when you log a service of its type, and the dashboard flags whichever comes due first.")
                }
            }
        }
        .sheet(item: $editingSchedule) { schedule in
            MaintenanceScheduleEditor(schedule: schedule, odometerUnit: odometerUnit) { updated in
                if let index = extraSchedules.firstIndex(where: { $0.id == updated.id }) { extraSchedules[index] = updated }
            }
        }
        .sheet(isPresented: $addingSchedule) {
            MaintenanceScheduleEditor(schedule: nil, odometerUnit: odometerUnit) { extraSchedules.append($0) }
        }
        .navigationTitle(editingVehicle == nil ? Text("Add Vehicle") : Text("Edit Vehicle")).navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }; ToolbarItem(placement: .confirmationAction) { Button("Save") { saveVehicle() }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) } }
        .onAppear {
            if let v = editingVehicle {
                name = v.name; make = v.make; model = v.model; vin = v.vin ?? ""
                if let y = v.year { yearStr = "\(y)" };
                fuelType = v.fuelType; odometerUnit = v.odometerUnit; fuelUnit = v.fuelUnit; efficiencyUnit = v.efficiencyUnit; currency = v.currency; maintenanceIntervalStr = "\(Int(v.maintenanceInterval))"; maintenanceIntervalMonthsStr = "\(Int(v.maintenanceIntervalMonths))"
                extraSchedules = v.extraMaintenanceSchedules
                if let cap = v.tankCapacity { tankCapacityStr = "\(cap)" }
                if let cap = v.batteryCapacity { batteryCapacityStr = "\(cap)" }
                usesAdBlue = v.usesAdBlue
                if let cap = v.adBlueCapacity { adBlueCapacityStr = "\(cap)" }
                if let budget = v.monthlyBudget { monthlyBudgetStr = budget.formatted(.number.precision(.fractionLength(0...2)).grouping(.never)) }
                defaultGrade = v.defaultFuelGrade
                customGradeLabel = v.customGradeLabel ?? ""
                photoData = v.photoData
            }
        }
        .onChange(of: fuelType) { _, newType in
            if newType == .electric {
                fuelUnit = .kwh
                efficiencyUnit = odometerUnit == .miles ? .miPerKWh : .kmPerKWh
            } else if fuelUnit == .kwh {
                fuelUnit = .gallons
                efficiencyUnit = odometerUnit == .miles ? .mpgUS : .l100km
            }
            // Keep the grade valid for the newly chosen fuel type.
            if let grade = defaultGrade, !newType.availableGrades.contains(grade) {
                defaultGrade = newType.defaultGrade
            } else if defaultGrade == nil {
                defaultGrade = newType.defaultGrade
            }
        }
    }
    
    private func saveVehicle() {
        let finalName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !finalName.isEmpty else { return }
        let parsedCapacity = Double(tankCapacityStr.replacingOccurrences(of: ",", with: "."))
        let parsedBatteryCapacity = Double(batteryCapacityStr.replacingOccurrences(of: ",", with: "."))
        // Only a diesel with the switch on keeps AdBlue settings.
        let finalUsesAdBlue = fuelType == .diesel && usesAdBlue
        let parsedAdBlueCapacity: Double? = finalUsesAdBlue ? Double(adBlueCapacityStr.replacingOccurrences(of: ",", with: ".")) : nil
        // Blank or zero clears the budget.
        let parsedBudget: Double? = Double(monthlyBudgetStr.replacingOccurrences(of: ",", with: ".")).flatMap { $0 > 0 ? $0 : nil }
        let trimmedVIN = vin.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let finalVIN: String? = trimmedVIN.isEmpty ? nil : trimmedVIN
        // Only meaningful alongside the "Other" grade.
        let trimmedGradeLabel = customGradeLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalGradeLabel: String? = (defaultGrade == .other && !trimmedGradeLabel.isEmpty) ? trimmedGradeLabel : nil
        
        @ObservedObject var targetVehicle: Vehicle
        
        if let v = editingVehicle {
            v.name = finalName; v.make = make; v.model = model; v.year = Int(yearStr); v.fuelType = fuelType; v.odometerUnit = odometerUnit; v.fuelUnit = fuelUnit; v.efficiencyUnit = efficiencyUnit; v.currency = currency; v.maintenanceInterval = Double(maintenanceIntervalStr) ?? 5000.0
            v.maintenanceIntervalMonths = Double(maintenanceIntervalMonthsStr) ?? 6.0
            v.extraMaintenanceSchedules = extraSchedules
            v.tankCapacity = parsedCapacity
            v.batteryCapacity = parsedBatteryCapacity
            v.usesAdBlue = finalUsesAdBlue
            v.adBlueCapacity = parsedAdBlueCapacity
            v.monthlyBudget = parsedBudget
            v.vin = finalVIN
            v.defaultFuelGrade = defaultGrade
            v.customGradeLabel = finalGradeLabel
            v.photoData = photoData
            targetVehicle = v
        } else {
            let newVehicle = Vehicle(name: finalName, make: make, model: model, year: Int(yearStr), fuelType: fuelType, odometerUnit: odometerUnit, fuelUnit: fuelUnit, efficiencyUnit: efficiencyUnit, currency: currency, tankCapacity: parsedCapacity, batteryCapacity: parsedBatteryCapacity)
            newVehicle.maintenanceInterval = Double(maintenanceIntervalStr) ?? 5000.0
            newVehicle.maintenanceIntervalMonths = Double(maintenanceIntervalMonthsStr) ?? 6.0
            newVehicle.extraMaintenanceSchedules = extraSchedules
            newVehicle.usesAdBlue = finalUsesAdBlue
            newVehicle.adBlueCapacity = parsedAdBlueCapacity
            newVehicle.monthlyBudget = parsedBudget
            newVehicle.vin = finalVIN
            newVehicle.defaultFuelGrade = defaultGrade
            newVehicle.customGradeLabel = finalGradeLabel
            newVehicle.photoData = photoData
            modelContext.insert(newVehicle); modelContext.insert(Trip(name: "Since Day One - \(newVehicle.name)", startDate: .distantPast, endDate: .distantFuture, vehicle: newVehicle))
            targetVehicle = newVehicle
            lastSelectedVehicleID = newVehicle.id.uuidString
        }
        
        try? modelContext.save()
        if UserDefaults.standard.bool(forKey: "smartRemindersEnabled") {
            SmartRemindersManager.shared.updateReminders(for: targetVehicle)
        }
        dismiss()
    }
}


