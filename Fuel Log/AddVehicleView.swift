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
    @State private var licensePlate: String = ""
    /// LPG or CNG in a second tank; nil for one tank.
    @State private var secondFuel: FuelGrade?
    @State private var secondFuelUnit: FuelUnit = .kilograms
    @State private var secondTankCapacityStr: String = ""
    @State private var purchasePriceStr: String = ""
    @State private var currentValueStr: String = ""
    @State private var hasPurchaseDate = false
    @State private var purchaseDate: Date = .now
    @State private var showingPurchase = false
    @State private var odometerReplaced = false
    @State private var odometerReplacedOn: Date = .now
    @State private var oldReadingStr: String = ""
    @State private var newReadingStr: String = "0"
    @State private var adBlueCapacityStr: String = ""
    @State private var maintenanceIntervalStr: String = "5000"
    @State private var maintenanceIntervalMonthsStr: String = "6"
    /// The dashboard shows whichever vehicle this names (see
    /// ContentView.selectedVehicle). A newly added vehicle takes it over so the
    /// user lands on the car they just created, not the one they were on.
    @AppStorage("lastSelectedVehicleID") private var lastSelectedVehicleID: String = ""
    /// See ServiceLogging - the maintenance interval fields hide with it.
    /// The stored values are untouched either way.
    @AppStorage(ServiceLogging.storageKey) private var serviceLoggingEnabled: Bool = true

    @State private var showingMoreDetails = false

    private var isNameEmpty: Bool { name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        Form {
            // The few things worth asking up front. Only the name is needed.
            Section {
                FormTextField(title: "Name", placeholder: "e.g., My Daily", text: $name)
                FormTextField(title: "Make", placeholder: "e.g., Honda", text: $make)
                FormTextField(title: "Model", placeholder: "e.g., Civic", text: $model)
                FormTextField(title: "Year", placeholder: "e.g., 2018", text: $yearStr, keyboardType: .numberPad)
                Picker("Fuel Type", selection: $fuelType) { ForEach(FuelType.allCases) { t in Text(t.displayName).tag(t) } }
            } header: {
                Text("Vehicle")
            } footer: {
                if isNameEmpty { Text("Give the vehicle a name to save it.") }
            }
            if fuelType.canHaveSecondFuel {
                Section {
                    Picker("Second Tank", selection: $secondFuel) {
                        Text("None").tag(nil as FuelGrade?)
                        Text(FuelGrade.lpg.displayName).tag(FuelGrade.lpg as FuelGrade?)
                        Text(FuelGrade.cng.displayName).tag(FuelGrade.cng as FuelGrade?)
                    }
                    if secondFuel == .cng {
                        Picker("CNG Unit", selection: $secondFuelUnit) {
                            ForEach(FuelUnit.naturalGasUnits.filter { $0.energyKind != .liquidFuel || $0 == fuelUnit }) { Text($0.displayName).tag($0) }
                        }
                    }
                    if let secondFuel {
                        FormTextField(title: "\(secondFuel.displayName) Capacity (\((secondFuel == .cng ? secondFuelUnit : fuelUnit).displayName))", placeholder: "Optional", text: $secondTankCapacityStr, keyboardType: .decimalPad)
                    }
                } footer: {
                    if secondFuel != nil {
                        Text("Each fill-up asks which tank it was for. Economy is measured on stretches driven on one fuel.")
                    }
                }
                .onChange(of: secondFuel) { keepEfficiencyUnitValid() }
                .onChange(of: secondFuelUnit) { keepEfficiencyUnitValid() }
            }
            Section("Units") {
                Picker("Currency", selection: $currency) { ForEach(Currency.allCases) { c in Text(c.rawValue).tag(c) } }
                Picker("Distance", selection: $odometerUnit) { ForEach(OdometerUnit.allCases) { u in Text(u.displayName).tag(u) } }
                // EVs and hydrogen cars have one unit; liquid fuel is gallons or litres.
                Picker("Fuel / Energy", selection: $fuelUnit) { ForEach(fuelUnitOptions) { u in Text(u.displayName).tag(u) } }
                Picker("Efficiency", selection: $efficiencyUnit) { ForEach(efficiencyUnitOptions) { u in Text(u.displayName).tag(u) } }
            }
            // Everything that can wait: closed for a new vehicle, open when
            // editing one so nothing already filled in is hidden.
            Section {
                DisclosureGroup(isExpanded: $showingMoreDetails) {
                    FormTextField(title: "License Plate", placeholder: "Optional", text: $licensePlate)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                    FormTextField(title: "VIN", placeholder: "17 characters (optional)", text: $vin)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                    // Vehicles that always take the same fuel set it once here
                    // instead of on every fill-up. Flex-fuel is excluded on purpose:
                    // choosing per fill-up is the whole point for those.
                    if fuelType == .gas || fuelType.logsFuelAndCharging {
                        Picker("Fuel Grade", selection: $defaultGrade) {
                            ForEach(fuelType.availableGrades) { grade in
                                Text(grade.displayName).tag(grade as FuelGrade?)
                            }
                        }
                        if defaultGrade == .other {
                            FormTextField(title: "Grade Name", placeholder: "e.g. Race Fuel", text: $customGradeLabel)
                        }
                    }
                    // A range extender is battery first, so its battery leads.
                    if fuelType == .rangeExtender { batteryCapacityField }
                    FormTextField(title: "Capacity (\(fuelUnit.displayName))", placeholder: fuelUnit == .kilograms ? "e.g., 5.6" : "e.g., 14.5", text: $tankCapacityStr, keyboardType: .decimalPad)
                    if fuelType == .plugInHybrid { batteryCapacityField }
                    // Per vehicle, not automatic for every diesel: older ones have no SCR system.
                    if fuelType == .diesel {
                        Toggle("Uses \(AdBlueNaming.name)", isOn: $usesAdBlue)
                        if usesAdBlue {
                            FormTextField(title: "\(AdBlueNaming.name) Tank (\(fuelUnit == .gallons ? String(localized: "gal") : String(localized: "L")))", placeholder: fuelUnit == .gallons ? "e.g., 5" : "e.g., 12", text: $adBlueCapacityStr, keyboardType: .decimalPad)
                        }
                    }
                    if serviceLoggingEnabled {
                        // Short unit so the label stays on one line next to the field.
                        let distUnitShort = odometerUnit == .miles ? String(localized: "mi") : String(localized: "km")
                        if !fuelType.hasEngineOil {
                            FormTextField(title: "Inspection Every (\(distUnitShort))", placeholder: "e.g., 5000", text: $maintenanceIntervalStr, keyboardType: .numberPad)
                            FormTextField(title: "Inspection Every (months)", placeholder: "e.g., 6", text: $maintenanceIntervalMonthsStr, keyboardType: .numberPad)
                        } else {
                            FormTextField(title: "Oil Change Every (\(distUnitShort))", placeholder: "e.g., 5000", text: $maintenanceIntervalStr, keyboardType: .numberPad)
                            FormTextField(title: "Oil Change Every (months)", placeholder: "e.g., 6", text: $maintenanceIntervalMonthsStr, keyboardType: .numberPad)
                        }
                    }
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
                                    Image(systemName: "photo.badge.plus")
                                        .font(.title)
                                    Text("Vehicle Photo")
                                        .font(.caption.weight(.bold))
                                        .multilineTextAlignment(.center)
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
                    .padding(.vertical, 8)
                } label: {
                    // The Mac sets the arrow right against the label.
                    Text("More Details").padding(.leading, MacWording.isMac ? 6 : 0)
                }
            }
            // Only for a car with a history; a new one just starts counting.
            if editingVehicle != nil {
                Section {
                    Toggle("Odometer Was Replaced", isOn: $odometerReplaced)
                    if odometerReplaced {
                        DatePicker("Replaced On", selection: $odometerReplacedOn, in: ...Date.now, displayedComponents: .date)
                        FormTextField(title: "Old Odometer Ended At", placeholder: "0", text: $oldReadingStr, keyboardType: .decimalPad)
                        FormTextField(title: "New Odometer Started At", placeholder: "0", text: $newReadingStr, keyboardType: .decimalPad)
                    }
                } footer: {
                    if odometerReplaced {
                        Text("Keep typing what the dashboard shows. The old distance is added for you, so economy and service reminders carry on.")
                    }
                }
            }
            Section {
                DisclosureGroup(isExpanded: $showingPurchase) {
                    FormTextField(title: "Purchase Price", placeholder: "\(currency.rawValue)", text: $purchasePriceStr, keyboardType: .decimalPad)
                    FormTextField(title: "Current Value", placeholder: "\(currency.rawValue)", text: $currentValueStr, keyboardType: .decimalPad)
                    Toggle("Purchase Date", isOn: $hasPurchaseDate)
                    if hasPurchaseDate {
                        DatePicker("Bought On", selection: $purchaseDate, in: ...Date.now, displayedComponents: .date)
                    }
                } label: {
                    // The Mac sets the arrow right against the label.
                    Text("Purchase and Value").padding(.leading, MacWording.isMac ? 6 : 0)
                }
            } footer: {
                if showingPurchase { Text("The value lost since you bought it is part of what the vehicle costs to own.") }
            }
        }
        .formTitle(editingVehicle == nil ? Text("Add Vehicle") : Text("Edit Vehicle"))
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button("Save") { saveVehicle() }.disabled(isNameEmpty) }
        }
        .onAppear {
            if let v = editingVehicle {
                showingMoreDetails = true
                name = v.name; make = v.make; model = v.model; vin = v.vin ?? ""
                licensePlate = v.licensePlate ?? ""
                if let day = v.odometerReplacedOn, let old = v.oldOdometerReading {
                    odometerReplaced = true; odometerReplacedOn = day
                    oldReadingStr = old.odometerString; newReadingStr = (v.newOdometerReading ?? 0).odometerString
                }
                secondFuel = v.secondFuel
                if let raw = v.secondFuelUnitRaw, let unit = FuelUnit(rawValue: raw) { secondFuelUnit = unit }
                if let capacity = v.secondTankCapacity { secondTankCapacityStr = Self.moneyText(capacity) }
                if let price = v.purchasePrice { purchasePriceStr = Self.moneyText(price) }
                if let value = v.currentValue { currentValueStr = Self.moneyText(value) }
                if let date = v.purchaseDate { hasPurchaseDate = true; purchaseDate = date }
                showingPurchase = v.purchasePrice != nil || v.currentValue != nil || v.purchaseDate != nil
                if let y = v.year { yearStr = "\(y)" };
                fuelType = v.fuelType; odometerUnit = v.odometerUnit; fuelUnit = v.fuelUnit; efficiencyUnit = v.efficiencyUnit; currency = v.currency; maintenanceIntervalStr = "\(Int(v.maintenanceInterval))"; maintenanceIntervalMonthsStr = "\(Int(v.maintenanceIntervalMonths))"
                if let cap = v.tankCapacity { tankCapacityStr = "\(cap)" }
                if let cap = v.batteryCapacity { batteryCapacityStr = "\(cap)" }
                usesAdBlue = v.usesAdBlue
                if let cap = v.adBlueCapacity { adBlueCapacityStr = "\(cap)" }
                defaultGrade = v.defaultFuelGrade
                customGradeLabel = v.customGradeLabel ?? ""
                photoData = v.photoData
            }
        }
        // Natural gas is sold in more than one kind of unit.
        .onChange(of: fuelUnit) { keepEfficiencyUnitValid() }
        .onChange(of: fuelType) { _, newType in
            if let saved = editingVehicle, newType == saved.fuelType {
                // Loading the saved type (onAppear fires this) or switching
                // back to it: keep the units the vehicle was saved with, so
                // opening Edit on a hydrogen or EV car never resets them.
                fuelUnit = saved.fuelUnit
                efficiencyUnit = saved.efficiencyUnit
            } else if let fixed = newType.fixedFuelUnit {
                // EV in kWh, hydrogen in kg.
                fuelUnit = fixed
                efficiencyUnit = EfficiencyUnit.defaultUnit(for: fixed.energyKind, odometerUnit: odometerUnit)
            } else if !newType.fuelUnits.contains(fuelUnit) || newType == .cng {
                fuelUnit = newType.fuelUnits[0]
                efficiencyUnit = EfficiencyUnit.defaultUnit(for: fuelUnit.energyKind, odometerUnit: odometerUnit)
            }
            if newType == .rangeExtender && editingVehicle?.fuelType != .rangeExtender {
                // Measured on its battery by default; MPG stays one tap away.
                // Not when loading a saved range extender: keep its chosen unit.
                efficiencyUnit = EfficiencyUnit.defaultUnit(for: .electricity, odometerUnit: odometerUnit)
            } else if !efficiencyUnitOptions.contains(efficiencyUnit) {
                efficiencyUnit = EfficiencyUnit.defaultUnit(for: fuelUnit.energyKind, odometerUnit: odometerUnit)
            }
            // Keep the grade valid for the newly chosen fuel type.
            if let grade = defaultGrade, !newType.availableGrades.contains(grade) {
                defaultGrade = newType.defaultGrade
            } else if defaultGrade == nil {
                defaultGrade = newType.defaultGrade
            }
        }
    }
    
    /// Whole amounts without a trailing ".0", in the region's own decimals.
    private static func moneyText(_ amount: Double) -> String {
        amount.formatted(.number.grouping(.never).precision(.fractionLength(0...2)))
    }

    /// Plate and purchase figures; an emptied field clears the stored value.
    private func applyDetails(to vehicle: Vehicle) {
        let plate = licensePlate.trimmingCharacters(in: .whitespacesAndNewlines)
        vehicle.licensePlate = plate.isEmpty ? nil : plate
        let second = fuelType.canHaveSecondFuel ? secondFuel : nil
        vehicle.secondFuel = second
        vehicle.secondFuelUnitRaw = second == .cng ? secondFuelUnit.rawValue : nil
        vehicle.secondTankCapacity = second == nil ? nil : Double(secondTankCapacityStr.decimalNormalized)
        vehicle.purchasePrice = Double(purchasePriceStr.decimalNormalized)
        vehicle.currentValue = Double(currentValueStr.decimalNormalized)
        vehicle.purchaseDate = hasPurchaseDate ? purchaseDate : nil
    }

    /// A range extender's battery is EV-sized (i3 REx: 33 kWh), a plug-in hybrid's small.
    private var batteryCapacityField: some View {
        FormTextField(title: "Capacity (kWh)", placeholder: fuelType == .rangeExtender ? "e.g., 33" : "e.g., 8.8", text: $batteryCapacityStr, keyboardType: .decimalPad)
    }

    /// Fill-up units that fit the chosen fuel type.
    private var fuelUnitOptions: [FuelUnit] {
        fuelType.fuelUnits
    }

    /// Efficiency units that fit the chosen fuel type. A plug-in hybrid or
    /// range extender can be measured on either its fuel or its charging.
    private var efficiencyUnitOptions: [EfficiencyUnit] {
        var kinds = [fuelUnit.energyKind]
        // A range extender is battery first, so its battery leads.
        if fuelType == .rangeExtender { kinds.insert(.electricity, at: 0) } else if fuelType.logsFuelAndCharging { kinds.append(.electricity) }
        if fuelType.canHaveSecondFuel, secondFuel == .cng, !kinds.contains(secondFuelUnit.energyKind) { kinds.append(secondFuelUnit.energyKind) }
        return kinds.flatMap { EfficiencyUnit.options(for: $0) }
    }

    private func keepEfficiencyUnitValid() {
        if !efficiencyUnitOptions.contains(efficiencyUnit) {
            efficiencyUnit = EfficiencyUnit.defaultUnit(for: fuelUnit.energyKind, odometerUnit: odometerUnit)
        }
    }

    private func saveVehicle() {
        let finalName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !finalName.isEmpty else { return }
        let parsedCapacity = Double(tankCapacityStr.decimalNormalized)
        let parsedBatteryCapacity = Double(batteryCapacityStr.decimalNormalized)
        // Only a diesel with the switch on keeps AdBlue settings.
        let finalUsesAdBlue = fuelType == .diesel && usesAdBlue
        let parsedAdBlueCapacity: Double? = finalUsesAdBlue ? Double(adBlueCapacityStr.decimalNormalized) : nil
        let trimmedVIN = vin.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let finalVIN: String? = trimmedVIN.isEmpty ? nil : trimmedVIN
        // Only meaningful alongside the "Other" grade.
        let trimmedGradeLabel = customGradeLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalGradeLabel: String? = (defaultGrade == .other && !trimmedGradeLabel.isEmpty) ? trimmedGradeLabel : nil
        
        @ObservedObject var targetVehicle: Vehicle
        
        if let v = editingVehicle {
            v.name = finalName; v.make = make; v.model = model; v.year = Int(yearStr); v.fuelType = fuelType; v.odometerUnit = odometerUnit; v.fuelUnit = fuelUnit; v.efficiencyUnit = efficiencyUnit; v.currency = currency; v.maintenanceInterval = Double(maintenanceIntervalStr) ?? 5000.0
            v.maintenanceIntervalMonths = Double(maintenanceIntervalMonthsStr) ?? 6.0
            v.tankCapacity = parsedCapacity
            v.batteryCapacity = parsedBatteryCapacity
            v.usesAdBlue = finalUsesAdBlue
            v.adBlueCapacity = parsedAdBlueCapacity
            v.vin = finalVIN
            applyDetails(to: v)
            if odometerReplaced, let old = Double(oldReadingStr.odometerNormalized), old > 0 {
                v.replaceOdometer(old: old, new: Double(newReadingStr.odometerNormalized) ?? 0, on: odometerReplacedOn)
            } else if !odometerReplaced {
                v.removeOdometerReplacement()
            }
            v.defaultFuelGrade = defaultGrade
            v.customGradeLabel = finalGradeLabel
            v.photoData = photoData
            targetVehicle = v
        } else {
            let newVehicle = Vehicle(name: finalName, make: make, model: model, year: Int(yearStr), fuelType: fuelType, odometerUnit: odometerUnit, fuelUnit: fuelUnit, efficiencyUnit: efficiencyUnit, currency: currency, tankCapacity: parsedCapacity, batteryCapacity: parsedBatteryCapacity)
            newVehicle.maintenanceInterval = Double(maintenanceIntervalStr) ?? 5000.0
            newVehicle.maintenanceIntervalMonths = Double(maintenanceIntervalMonthsStr) ?? 6.0
            newVehicle.usesAdBlue = finalUsesAdBlue
            newVehicle.adBlueCapacity = parsedAdBlueCapacity
            newVehicle.vin = finalVIN
            applyDetails(to: newVehicle)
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


