import SwiftUI
import CoreData
import CoreLocation
import MapKit
import PhotosUI
import ActivityKit
import UniformTypeIdentifiers
import FuelLogShared

enum FillUpEntryMode: String, CaseIterable, Identifiable {
    case fuel = "Fuel"
    case charge = "Charge"
    var id: String { rawValue }
}

struct AddFillUpView: View {
    @Environment(\.managedObjectContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @FetchRequest(sortDescriptors: []) private var previousLocationsResults: FetchedResults<GasLocation>
    private var previousLocations: [GasLocation] { Array(previousLocationsResults) }
    
    @ObservedObject var vehicle: Vehicle
    var editingFillUp: FillUp?
    var entryMode: FillUpEntryMode? = nil
    /// Values from a charging session that just ended (see ChargingSessionCoordinator).
    var prefill: ChargePrefill? = nil
    
    private var isChargeMode: Bool {
        // A new log for an electric vehicle is always a charge, whatever way the
        // form was opened (quick action, shortcut, the dashboard button...).
        if vehicle.fuelType == .electric, editingFillUp == nil { return true }
        if let entryMode { return entryMode == .charge }
        if let f = editingFillUp { return f.unit == .kwh }
        return vehicle.fuelType == .electric
    }
    
    @StateObject private var locationManager = CurrentLocationManager()
    @State private var nearbyLocations: [LocationSuggestion] = []
    
    @State private var date: Date = .now
    @State private var locationName: String = ""
    @State private var latitude: Double = 0
    @State private var longitude: Double = 0
    @State private var showingMapPicker = false
    
    @State private var isCrossBorder: Bool = false
    @State private var foreignUnit: FuelUnit = .liters
    @State private var foreignCurrency: Currency = .cad
    @AppStorage("lastExchangeRate") private var lastExchangeRate: Double = 1.0
    @State private var exchangeRateStr: String = ""
    @AppStorage("liveActivityEnabled") private var liveActivityEnabled: Bool = true
    /// See `PriceEntry`: the price field is typed in cents when on. Every
    /// read of `pricePerUnitStr` goes through `typedPricePerUnit`, and every
    /// write through `priceFieldText(_:)`, so the conversion lives in one place.
    @AppStorage(PriceEntry.centsKey) private var priceEntryInCents: Bool = false
    private var priceScale: Double { priceEntryInCents ? 100 : 1 }
    /// The price field as a per-unit price in currency units (dollars), or nil
    /// if it isn't a number.
    private var typedPricePerUnit: Double? {
        Double(pricePerUnitStr.decimalNormalized).map { $0 / priceScale }
    }
    /// A per-unit price in currency units, formatted for the price field.
    private func priceFieldText(_ perUnit: Double) -> String { formatNumber(perUnit * priceScale) }
    
    @State private var odometerStr: String = ""
    /// Drivers who reset a trip meter at the pump type that instead; the
    /// choice sticks.
    @AppStorage("entersTripMeter") private var entersTripMeter = false
    @State private var tripMeterStr: String = ""
    @State private var volumeStr: String = ""
    @State private var pricePerUnitStr: String = ""
    @State private var totalCostStr: String = ""
    @State private var isFullTank: Bool = true
    @State private var missedPrevious = false
    /// The LPG or natural gas tank of a two-tank car is being filled.
    @State private var usesSecondFuel = false
    // EV charging session details (charge mode only).
    @State private var chargerType: ChargerType?
    @State private var startSoCStr: String = ""
    @State private var endSoCStr: String = ""
    @State private var hoursStr: String = ""
    @State private var minutesStr: String = ""
    @State private var sessionFeeStr: String = ""
    // Home rate plan pricing (see RatePlans.swift).
    @AppStorage(RatePlanStore.key) private var ratePlansData: Data = Data()
    @State private var selectedRatePlanID: UUID?
    /// Once the user picks a plan themselves, changing the date no longer swaps it.
    @State private var ratePlanPickedByHand = false
    /// Set once the user types a price or total by hand, so the plan stops
    /// overwriting it; "Use plan rate" clears it.
    @State private var planPriceOverridden = false
    /// True when the price shown is the one the log was saved with (an Edit Log
    /// opened on a plan-priced charge), as opposed to typed by hand.
    @State private var planPriceIsSaved = false
    /// What the plan itself last wrote into the price and total fields, so
    /// `onChange` can tell the plan's own writes from the user typing - without
    /// this, applying the plan while the price field had focus counted as a
    /// manual edit and immediately re-set the override.
    @State private var lastPlanPrice = ""
    @State private var lastPlanTotal = ""
    @State private var fuelGrade: FuelGrade?
    @State private var customGradeLabel: String = ""
    @State private var notes: String = ""
    
    // Receipt Scanning
    @State private var scannedImage: UIImage?
    @State private var pdfData: Data?
    @State private var isScanningReceipt = false
    @State private var isParsingReceipt = false
    @State private var showingScannerUnavailableAlert = false
    @State private var receiptPickerItem: PhotosPickerItem?
    /// Highlights the receipt row while a drag is over it. iPad's multitasking
    /// makes dragging a receipt photo in from Photos a real path, not just the
    /// scan button or the picker.
    @State private var isTargetingReceiptDrop = false

    // Live Activity (running fuel cost while filling out the form)
    @State private var liveActivity: Activity<FuelFillUpAttributes>?
    
    enum FillUpFocus { case odometer, volume, price, totalCost }
    @FocusState private var focusedField: FillUpFocus?
    @State private var recentEdits: [FillUpFocus] = []

    /// What this fill-up is measured in: the tank being filled decides.
    private var logUnit: FuelUnit { usesSecondFuel ? vehicle.secondFuelUnit : vehicle.fuelUnit }

    /// The last fill-up's reading, which is where a trip meter was reset.
    private var previousOdometer: Double? {
        (vehicle.fillUps ?? []).filter { $0.date < date && $0.odometer != nil }.max { $0.date < $1.date }?.odometer
    }
    private var usesTripMeter: Bool { entersTripMeter && editingFillUp == nil && previousOdometer != nil }
    private var tripMeterValue: Double? { Double(tripMeterStr.odometerNormalized).flatMap { $0 > 0 ? $0 : nil } }

    /// The car's true total, from whichever of the two was typed.
    private var enteredOdometer: Double? {
        if usesTripMeter, let base = previousOdometer { return tripMeterValue.map { base + $0 } }
        return vehicle.totalOdometer(Double(odometerStr.odometerNormalized), on: date)
    }

    /// The unit across the border: gallons and liters swap; gases are sold in
    /// one unit everywhere that matters here.
    private static func foreignUnit(for unit: FuelUnit) -> FuelUnit {
        switch unit {
        case .gallons: return .liters
        case .liters: return .gallons
        case .kilograms, .kwh, .cubicMeters: return unit
        }
    }

    /// What to search the map for.
    private var stationQuery: String {
        if vehicle.fuelType == .hydrogen { return "Hydrogen Station" }
        switch usesSecondFuel ? vehicle.secondFuel : vehicle.fuelType.defaultGrade {
        case .lpg: return "LPG Autogas Station"
        case .cng: return "CNG Station"
        default: return "Gas Station"
        }
    }

    /// Another fill-up or charge of the same kind comes before this one.
    private var hasEarlierLog: Bool {
        (vehicle.fillUps ?? []).contains { $0.id != editingFillUp?.id && $0.date < date && ($0.unit == .kwh) == isChargeMode }
    }

    var locationSuggestions: [LocationSuggestion] {
        LocationSuggestion.ranked(saved: savedLocationsForThisLog, nearby: nearbyLocations, query: locationName, userLocation: locationManager.location)
    }

    /// Saved places where this kind of energy was bought before: a charge
    /// doesn't suggest petrol stations, a hydrogen fill doesn't suggest
    /// chargers. Places with no fill-ups yet stay, as they always did.
    private var savedLocationsForThisLog: [GasLocation] {
        let kind: EnergyKind = isChargeMode ? .electricity : logUnit.energyKind
        return previousLocations.filter { location in
            let fills = location.fillUps ?? []
            return fills.isEmpty || fills.contains { $0.unit.energyKind == kind }
        }
    }

    // MARK: Home rate plan helpers

    private var ratePlans: [RatePlan] { RatePlanStore.decode(ratePlansData) }

    /// Only home charging is priced from a plan.
    private var selectedRatePlan: RatePlan? {
        guard isChargeMode, chargerType == .home, let id = selectedRatePlanID else { return nil }
        return ratePlans.first { $0.id == id }
    }

    private var typedVolume: Double? {
        guard let value = Double(volumeStr.decimalNormalized), value > 0 else { return nil }
        return value
    }

    /// The selected plan applied to what's been entered: kWh typed, the log's
    /// date and time as the session start, and the duration if given.
    private var planBreakdown: RatePlan.Breakdown? {
        guard let plan = selectedRatePlan, let kWh = typedVolume else { return nil }
        return plan.breakdown(kWh: kWh, start: date, minutes: durationMinutesValue, householdKWhBefore: householdKWhBeforeThisCharge)
    }

    /// For a tiered plan: what the household had used by this charge in its
    /// calendar month - the plan's baseline plus home charges logged earlier in
    /// the month (any vehicle; the meter is shared). Zero for other plan types.
    private var householdKWhBeforeThisCharge: Double {
        guard let plan = selectedRatePlan, plan.isTiered else { return 0 }
        let baseline = plan.tierBaselineKWh ?? 0
        guard let month = Calendar.current.westernMonths.dateInterval(of: .month, for: date) else { return baseline }
        let start = month.start, end = month.end
        let inMonth = (try? modelContext.fetch(FillUp.self, predicate: NSPredicate(format: "date >= %@ AND date < %@", start as NSDate, end as NSDate))) ?? []
        let editingID = editingFillUp?.id
        let earlier = inMonth.filter { $0.unit == .kwh && $0.chargerType == .home && $0.date < date && $0.id != editingID }
        return baseline + earlier.map(\.volume).reduce(0, +)
    }

    /// Everything the plan's price depends on. Watched as one value so a single
    /// modifier re-applies the plan, rather than a pile of `onChange`s on an
    /// already large body.
    private struct RatePlanInputs: Equatable {
        var volume: String
        var date: Date
        var hours: String
        var minutes: String
        var planID: UUID?
        var charger: ChargerType?
    }

    private var ratePlanInputs: RatePlanInputs {
        RatePlanInputs(volume: volumeStr, date: date, hours: hoursStr, minutes: minutesStr, planID: selectedRatePlanID, charger: chargerType)
    }

    /// Writes the plan's blended price (and the resulting total) into the form.
    private func applyRatePlan() {
        // A new home charge uses the one plan that applies on its date (the only
        // plan, or the current season's), following the date until one is picked.
        if isChargeMode, chargerType == .home, editingFillUp == nil, !ratePlanPickedByHand,
           let match = RatePlan.bestMatch(in: ratePlans, on: date, vehicleID: vehicle.id), match.id != selectedRatePlanID {
            selectedRatePlanID = match.id
        }
        guard !planPriceOverridden, let breakdown = planBreakdown else { return }
        // Five places so kWh x price reproduces the plan's cost closely.
        var rate = String(format: "%.5f", breakdown.blendedRate * priceScale)
        while rate.contains("."), rate.hasSuffix("0") { rate.removeLast() }
        if rate.hasSuffix(".") { rate.removeLast() }
        let total = formatNumber(breakdown.cost, isCurrency: true)
        lastPlanPrice = rate
        lastPlanTotal = total
        pricePerUnitStr = rate
        totalCostStr = total
        recentEdits = [.volume, .price]
    }

    @ViewBuilder private var ratePlanRows: some View {
        if chargerType == .home {
            Picker("Rate Plan", selection: Binding(get: { selectedRatePlanID }, set: { selectedRatePlanID = $0; ratePlanPickedByHand = true; planPriceOverridden = false; planPriceIsSaved = false })) {
                Text("None").tag(nil as UUID?)
                ForEach(ratePlans) { plan in Text(plan.name).tag(plan.id as UUID?) }
            }
            NavigationLink("Manage Rate Plans") { RatePlansView() }
            if let plan = selectedRatePlan {
                if !plan.isActive(on: date), let season = plan.seasonText {
                    Label("\(plan.name) is set for \(season), but this charge is dated outside it.", systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote).foregroundStyle(Color.warningText)
                }
                if plan.isTiered, !planPriceOverridden, let breakdown = planBreakdown {
                    ForEach(Array(breakdown.tierSlices.enumerated()).filter { $0.element.kWh > 0 }, id: \.offset) { index, slice in
                        LabeledContent("Tier \(index + 1)", value: String(format: "%.1f kWh × %@", locale: .current, slice.kWh, RatePlan.priceText(slice.rate)))
                    }
                    Text("Tiers use the calendar month: this plan's baseline plus home charges already logged this month.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if plan.kind == .timeOfUse, !planPriceOverridden, let breakdown = planBreakdown {
                    LabeledContent("Off-Peak", value: String(format: "%.1f kWh × %@", locale: .current, breakdown.offPeakKWh, RatePlan.priceText(plan.offPeakRate)))
                    LabeledContent("Peak", value: String(format: "%.1f kWh × %@", locale: .current, breakdown.peakKWh, RatePlan.priceText(plan.peakRate)))
                    if durationMinutesValue == nil {
                        Text("No duration entered, so the whole session is priced at the rate in effect when it started.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                if planPriceOverridden {
                    Text(planPriceIsSaved ? LocalizedStringKey("Showing the price this charge was saved with.") : LocalizedStringKey("Price set by hand - the plan isn't applied."))
                        .font(.footnote).foregroundStyle(.secondary)
                    Button {
                        focusedField = nil
                        planPriceOverridden = false
                        planPriceIsSaved = false
                        applyRatePlan()
                    } label: {
                        // The whole row, not just the words: a borderless button in a
                        // Form row only responded to taps on its text.
                        Text(planPriceIsSaved ? LocalizedStringKey("Re-price from plan") : LocalizedStringKey("Use plan rate"))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                }
            }
        }
    }

    // MARK: EV charging session helpers

    /// A flat per-session fee applies to public chargers only (and to an
    /// unspecified type, which could be one); a home charger never has one.
    private var sessionFeeApplies: Bool { isChargeMode && chargerType != .home }

    private var sessionFeeValue: Double {
        guard sessionFeeApplies else { return 0 }
        return max(0, Double(sessionFeeStr.decimalNormalized) ?? 0)
    }

    private var durationMinutesValue: Int? {
        let hours = Int(hoursStr) ?? 0
        let minutes = Int(minutesStr) ?? 0
        let total = max(0, hours) * 60 + max(0, minutes)
        return total > 0 ? total : nil
    }

    /// Battery percentages, clamped to a real 0-100 range.
    private func parsedSoC(_ text: String) -> Double? {
        guard let value = Double(text.decimalNormalized) else { return nil }
        return min(max(value, 0), 100)
    }
    private var startSoCValue: Double? { parsedSoC(startSoCStr) }
    private var endSoCValue: Double? { parsedSoC(endSoCStr) }

    /// Average charging speed for what's been typed so far, shown live.
    private var liveAverageKW: Double? {
        guard isChargeMode, let kWh = enteredVolumeInVehicleUnit, let minutes = durationMinutesValue else { return nil }
        return FillUp.averageChargingKW(kWh: kWh, minutes: minutes)
    }

    /// kWh implied by the battery percentages and the vehicle's battery size,
    /// offered when no kWh has been entered yet.
    private var estimatedKWhFromSoC: Double? {
        guard let start = startSoCValue, let end = endSoCValue else { return nil }
        return vehicle.estimatedKWh(fromSoC: start, toSoC: end)
    }

    private var socOrderIsWrong: Bool {
        if let start = startSoCValue, let end = endSoCValue { return end <= start }
        return false
    }

    /// The volume being entered, in the vehicle's own fuel unit - converted
    /// from the foreign unit for a cross-border fill, and derived from total /
    /// price when volume itself wasn't typed (matching `saveFillUp`).
    private var enteredVolumeInVehicleUnit: Double? {
        let typed = Double(volumeStr.decimalNormalized)
        let derived: Double? = {
            guard let total = Double(totalCostStr.decimalNormalized),
                  let price = typedPricePerUnit, price > 0 else { return nil }
            return max(0, total - sessionFeeValue) / price
        }()
        guard var vol = typed ?? derived, vol > 0 else { return nil }
        if isCrossBorder, foreignUnit != logUnit {
            if logUnit == .gallons && foreignUnit == .liters { vol *= 0.264172 }
            else if logUnit == .liters && foreignUnit == .gallons { vol *= 3.78541 }
        }
        return vol
    }

    /// Non-blocking notice shown under the Full Tank switch when it's on but the
    /// amount is far below what this vehicle usually takes. A partial fill left
    /// flagged "full" makes that stretch's MPG too high and the next one too
    /// low, and the app can't tell on its own. Never shown for charging, with
    /// the switch off, or before the vehicle has enough history.
    private var smallFullTankWarning: String? {
        guard !isChargeMode, isFullTank,
              let vol = enteredVolumeInVehicleUnit,
              vehicle.isSuspiciouslySmallFullTank(volume: vol, excluding: editingFillUp?.id, secondFuel: usesSecondFuel),
              let usual = vehicle.usualFullTankVolume(excluding: editingFillUp?.id, secondFuel: usesSecondFuel) else { return nil }
        let unit = logUnit.word(for: vol, digits: 1...1)
        return String(format: String(localized: "%.1f %@ is much less than this vehicle's usual full tank (about %.1f). If you didn't fill it all the way, mark it as a partial fill so MPG isn't thrown off."), locale: .current, vol, unit, usual)
    }

    var body: some View {
        Form {
            Section {
                if let scannedImage {
                    ZStack(alignment: .topTrailing) {
                        Image(uiImage: scannedImage)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 200)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .accessibilityLabel("Receipt photo")
                            .frame(maxWidth: .infinity)

                        Button(action: { self.scannedImage = nil }) {
                            Image(systemName: "xmark.circle.fill")
                                .font(.title)
                                .foregroundColor(.red)
                                .background(Color.white.clipShape(Circle()))
                                .padding(8)
                        }
                        .accessibilityLabel("Remove Receipt")
                    }
                    .onDrop(of: [.image], isTargeted: $isTargetingReceiptDrop) { handleReceiptDrop($0) }
                } else {
                    VStack(spacing: 12) {
                        Button(action: {
                            #if targetEnvironment(simulator)
                            showingScannerUnavailableAlert = true
                            #else
                            isScanningReceipt = true
                            #endif
                        }) {
                            HStack {
                                Image(systemName: "doc.viewfinder")
                                    .font(.title2)
                                    .attachmentIconColumn()
                                Text("Scan Receipt for Auto-Fill")
                                    .fontWeight(.semibold)
                                Spacer()
                                if isParsingReceipt {
                                    ProgressView()
                                }
                            }
                            .padding(.vertical, 6)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .iPhoneOnly()
                        Divider().iPhoneOnly()
                        PhotosPicker(selection: $receiptPickerItem, matching: .images, photoLibrary: .shared()) {
                            HStack {
                                Image(systemName: "photo.on.rectangle")
                                    .font(.title2)
                                    .attachmentIconColumn()
                                Text("Choose Receipt Photo")
                                    .fontWeight(.semibold)
                                Spacer()
                                #if targetEnvironment(macCatalyst)
                                // The scan button that shows this on iPhone is
                                // hidden on the Mac, so the picker carries it.
                                if isParsingReceipt {
                                    ProgressView()
                                }
                                #endif
                            }
                            .padding(.vertical, 6)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    // A drop target for dragging a receipt in from Photos or Files,
                    // on top of the scan and picker buttons - iPad's multitasking
                    // makes that a real path to expect, not just a phone affordance.
                    .onDrop(of: [.image], isTargeted: $isTargetingReceiptDrop) { handleReceiptDrop($0) }
                }
                PDFAttachmentRow(pdf: $pdfData, title: locationName.isEmpty ? vehicle.name : locationName)
            }
            .listRowBackground(isTargetingReceiptDrop ? Color.accentColor.opacity(0.15) : Color(uiColor: .secondarySystemGroupedBackground))
            
            Section("General Info") {
                DatePicker("Date", selection: $date)
                LocationField(title: "Location", placeholder: "e.g., Costco", text: $locationName) { showingMapPicker = true }
                
                if !locationSuggestions.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(locationSuggestions, id: \.self) { sug in
                                Button(action: {
                                    locationName = sug.name
                                    latitude = sug.latitude
                                    longitude = sug.longitude
                                }) {
                                    HStack(spacing: 4) {
                                        Image(systemName: sug.isNearby ? "location.fill" : "clock.arrow.circlepath")
                                        Text(sug.name)
                                    }
                                    .font(.caption.weight(.bold))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(Color.accentColor.opacity(0.15))
                                    .foregroundColor(.accentColor)
                                    .clipShape(Capsule())
                                }
                                .buttonStyle(PlainButtonStyle())
                            }
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 12, trailing: 16))
                }
                
                if usesTripMeter, let base = previousOdometer {
                    FormTextField(title: "Trip Meter (\(vehicle.odometerUnit.displayName))", placeholder: "0.0", text: $tripMeterStr, keyboardType: .decimalPad)
                        .focused($focusedField, equals: .odometer)
                    // Shows its sum, so a trip meter that wasn't reset at the
                    // last fill-up is noticed before it is saved.
                    Text("\(vehicle.odometerUnit.text(for: base)) at the last fill-up, \(vehicle.odometerUnit.text(for: base + (tripMeterValue ?? 0))) now")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    FormTextField(title: "Odometer (\(vehicle.odometerUnit.displayName))", placeholder: "0.0", text: $odometerStr, keyboardType: .decimalPad)
                        .focused($focusedField, equals: .odometer)
                    if let total = vehicle.totalOdometer(Double(odometerStr.odometerNormalized), on: date), total != Double(odometerStr.odometerNormalized) {
                        Text("\(vehicle.odometerUnit.text(for: total)) in all, with the replaced odometer")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                if editingFillUp == nil, previousOdometer != nil {
                    Button(entersTripMeter ? "Enter Odometer Instead" : "Enter Trip Meter Instead") { entersTripMeter.toggle() }
                        .font(.footnote.weight(.semibold))
                        .buttonStyle(.borderless)
                }
            }
            
            if editingFillUp == nil && !isChargeMode {
                Section("Cross Border") {
                    Toggle("Enable Cross Border", isOn: $isCrossBorder)
                    if isCrossBorder {
                        // Hydrogen is sold by the kilogram everywhere, so only
                        // liquid fuel offers a foreign unit.
                        if logUnit.energyKind == .liquidFuel {
                            Picker("Foreign Unit", selection: $foreignUnit) {
                                ForEach(FuelUnit.liquidUnits) { u in Text(u.displayName).tag(u) }
                            }
                        }
                        Picker("Foreign Currency", selection: $foreignCurrency) {
                            ForEach(Currency.allCases) { c in Text(c.rawValue).tag(c) }
                        }
                        FormTextField(title: "Rate (1 \(vehicle.currencyRaw) = X \(foreignCurrency.rawValue))", placeholder: "e.g., 1.35", text: $exchangeRateStr, keyboardType: .decimalPad)
                    }
                }
            }
            
            let detailsTitle: LocalizedStringKey = isChargeMode ? "Charge Details" : (vehicle.fuelType == .hydrogen ? "Hydrogen Details" : "Fuel Details")
            Section(detailsTitle) {
                let currentUnit = isChargeMode ? FuelUnit.kwh : (isCrossBorder ? foreignUnit : logUnit)
                let currentCurrency = isCrossBorder ? foreignCurrency : vehicle.currency

                if !isChargeMode, let second = vehicle.secondFuel {
                    Picker("Tank", selection: $usesSecondFuel) {
                        Text(vehicle.fuelType.displayName).tag(false)
                        Text(second.displayName).tag(true)
                    }
                    .pickerStyle(.segmented)
                    // A foreign unit chosen for one tank means nothing for the other.
                    .onChange(of: usesSecondFuel) { foreignUnit = Self.foreignUnit(for: logUnit) }
                }
                
                FormTextField(title: "Price / \(currentUnit.displayName)\(priceEntryInCents ? " (¢)" : "")", placeholder: priceEntryInCents ? "0.0" : "0.00", text: $pricePerUnitStr, keyboardType: .decimalPad)
                    .focused($focusedField, equals: .price)
                    .onChange(of: pricePerUnitStr) { _, _ in if focusedField == .price { fieldEdited(.price); if selectedRatePlan != nil, pricePerUnitStr != lastPlanPrice { planPriceOverridden = true; planPriceIsSaved = false } } }
                
                FormTextField(title: "Volume (\(currentUnit.displayName))", placeholder: "0.0", text: $volumeStr, keyboardType: .decimalPad)
                    .focused($focusedField, equals: .volume)
                    .onChange(of: volumeStr) { _, _ in if focusedField == .volume { fieldEdited(.volume) } }
                
                FormTextField(title: "Total Cost (\(currentCurrency.rawValue))", placeholder: "0.00", text: $totalCostStr, keyboardType: .decimalPad)
                    .focused($focusedField, equals: .totalCost)
                    .onChange(of: totalCostStr) { _, _ in if focusedField == .totalCost { fieldEdited(.totalCost); if selectedRatePlan != nil, totalCostStr != lastPlanTotal { planPriceOverridden = true; planPriceIsSaved = false } } }
                
                if !isChargeMode {
                    let grades = usesSecondFuel ? [] : vehicle.fuelType.availableGrades
                    if !grades.isEmpty {
                        Picker("Fuel Grade", selection: $fuelGrade) {
                            Text("Not Recorded").tag(nil as FuelGrade?)
                            ForEach(grades) { grade in
                                Text(grade.displayName).tag(grade as FuelGrade?)
                            }
                        }
                        if fuelGrade == .other {
                            FormTextField(title: "Grade Name", placeholder: "e.g. Race Fuel", text: $customGradeLabel)
                        }
                    }
                    Toggle("Full Tank", isOn: $isFullTank)
                    if let warning = smallFullTankWarning {
                        VStack(alignment: .leading, spacing: 8) {
                            Label(warning, systemImage: "exclamationmark.triangle.fill")
                                .font(.footnote)
                                .foregroundStyle(Color.warningText)
                            Button("Mark as Partial Fill") { isFullTank = false }
                                .font(.footnote.weight(.semibold))
                                .buttonStyle(.borderless)
                        }
                    }
                }
                // Nothing can be missing before a vehicle's very first log.
                if hasEarlierLog || missedPrevious {
                    Toggle(isOn: $missedPrevious) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(isChargeMode ? "Missed a Charge Before This" : "Missed a Fill-Up Before This")
                            if missedPrevious {
                                Text("Economy starts fresh from here, so the gap can't skew it.")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            if isChargeMode {
                Section("Charging Session") {
                    Picker("Charger Type", selection: $chargerType) {
                        Text("Not Recorded").tag(nil as ChargerType?)
                        ForEach(ChargerType.allCases) { type in
                            Label(type.displayName, systemImage: type.systemImage).tag(type as ChargerType?)
                        }
                    }
                    ratePlanRows
                    FormTextField(title: "Battery Start (%)", placeholder: "e.g., 20", text: $startSoCStr, keyboardType: .decimalPad)
                    FormTextField(title: "Battery End (%)", placeholder: "e.g., 80", text: $endSoCStr, keyboardType: .decimalPad)
                    if socOrderIsWrong {
                        Label("End % should be higher than start %.", systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote).foregroundStyle(Color.warningText)
                    }
                    if volumeStr.isEmpty, let estimate = estimatedKWhFromSoC {
                        Button("Estimate \(String(format: "%.1f", locale: .current, estimate)) kWh from battery %") {
                            volumeStr = formatNumber(estimate)
                            fieldEdited(.volume)
                        }
                        .buttonStyle(.borderless)
                    }
                    FormTextField(title: "Hours", placeholder: "0", text: $hoursStr, keyboardType: .numberPad)
                    FormTextField(title: "Minutes", placeholder: "0", text: $minutesStr, keyboardType: .numberPad)
                    if sessionFeeApplies {
                        FormTextField(title: "Session Fee (\(vehicle.currency.rawValue))", placeholder: "0.00", text: $sessionFeeStr, keyboardType: .decimalPad)
                            .onChange(of: sessionFeeStr) { _, _ in recalculateFields() }
                    }
                    if let kw = liveAverageKW {
                        LabeledContent("Average Speed", value: String(format: "%.1f kW", locale: .current, kw))
                    }
                }
            }
            Section("Notes") { TextEditor(text: $notes).frame(minHeight: 80) }
        }
        .onChange(of: ratePlanInputs) { _, _ in applyRatePlan() }
        .formTitle(editingFillUp == nil ? (isChargeMode ? Text("Log Charge") : (vehicle.fuelType == .hydrogen ? Text("Log Hydrogen") : Text("Log Fuel"))) : Text("Edit Log"))
        .toolbar { 
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { 
                Button("Save") { saveFillUp() }
                    .disabled((volumeStr.isEmpty ? 0 : 1) + (pricePerUnitStr.isEmpty ? 0 : 1) + (totalCostStr.isEmpty ? 0 : 1) < 2) 
            } 
        }
        .sheet(isPresented: $showingMapPicker) { NavigationStack { LocationPickerView(latitude: $latitude, longitude: $longitude, locationName: $locationName) } }
        .fullScreenCover(isPresented: $isScanningReceipt) {
            DocumentScanner(scannedImage: $scannedImage)
                .ignoresSafeArea()
        }
        .alert("Scanner Unavailable", isPresented: $showingScannerUnavailableAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Receipt scanning requires a physical device with a camera. It isn't available in the Simulator.")
        }
        .onChange(of: scannedImage) { _, newImage in
            guard let newImage = newImage else { return }
            isParsingReceipt = true
            ReceiptParser.parse(image: newImage, isFuel: true) { t, v, p, station in
                Task { @MainActor in
                    if let station, locationName.isEmpty { locationName = station }
                    if let t, totalCostStr.isEmpty { totalCostStr = String(format: "%.2f", t); recentEdits.append(.totalCost) }
                    if let v, volumeStr.isEmpty { volumeStr = String(format: "%.3f", v); recentEdits.append(.volume) }
                    if let p, pricePerUnitStr.isEmpty { pricePerUnitStr = priceFieldText(p); recentEdits.append(.price) }
                    recalculateFields()
                    isParsingReceipt = false
                }
            }
        }
        .onChange(of: receiptPickerItem) { _, newItem in
            Task {
                if let data = try? await newItem?.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                    await MainActor.run { scannedImage = image }
                }
                receiptPickerItem = nil
            }
        }
        .onDisappear {
            // Whether saved or cancelled, the ended session has been dealt with.
            if prefill != nil { ChargingSessionCoordinator.shared.consumePending() }
        }
        .onAppear {
            if let prefill, editingFillUp == nil {
                date = prefill.date
                chargerType = prefill.chargerType
                if let kWh = prefill.kWh { volumeStr = formatNumber(kWh) }
                if let price = prefill.pricePerKWh {
                    pricePerUnitStr = priceFieldText(price)
                    planPriceOverridden = true
                    if let kWh = prefill.kWh { totalCostStr = String(format: "%.2f", kWh * price) }
                }
                if let v = prefill.startSoC { startSoCStr = formatNumber(v) }
                if let v = prefill.endSoC { endSoCStr = formatNumber(v) }
                hoursStr = prefill.durationMinutes >= 60 ? String(prefill.durationMinutes / 60) : ""
                minutesStr = prefill.durationMinutes % 60 > 0 ? String(prefill.durationMinutes % 60) : ""
                if let name = prefill.ratePlanName, let plan = ratePlans.first(where: { $0.name == name }) {
                    selectedRatePlanID = plan.id
                    ratePlanPickedByHand = true
                }
                recalculateFields()
            }
            if let f = editingFillUp { 
                date = f.date
                locationName = f.location?.name ?? ""
                latitude = f.location?.latitude ?? 0
                longitude = f.location?.longitude ?? 0
                pdfData = f.pdfData
                if let o = vehicle.dashboardOdometer(f.odometer, on: f.date) { odometerStr = o.odometerString }
                volumeStr = "\(f.volume)"
                pricePerUnitStr = priceFieldText(f.pricePerUnit)
                totalCostStr = String(format: "%.2f", f.totalCost)
                isFullTank = f.isFullTank
                usesSecondFuel = f.isSecondFuel
                missedPrevious = f.missedPrevious
                chargerType = f.chargerType
                if let v = f.startSoC { startSoCStr = formatNumber(v) }
                if let v = f.endSoC { endSoCStr = formatNumber(v) }
                if let minutes = f.durationMinutes {
                    hoursStr = minutes >= 60 ? String(minutes / 60) : ""
                    minutesStr = minutes % 60 > 0 ? String(minutes % 60) : ""
                }
                if let fee = f.sessionFee, fee > 0 { sessionFeeStr = formatNumber(fee, isCurrency: true) }
                // Keep the price the log was saved with; re-pricing from a plan
                // that may have changed since is opt-in ("Use plan rate").
                if let name = f.ratePlanName, let plan = ratePlans.first(where: { $0.name == name }) {
                    selectedRatePlanID = plan.id
                    planPriceOverridden = true
                    planPriceIsSaved = true
                }
                fuelGrade = f.fuelGrade
                customGradeLabel = f.customGradeLabel ?? ""
                notes = f.notes
                if let rData = f.receiptData { scannedImage = UIImage(data: rData) }
            } else {
                if let lastOdo = vehicle.dashboardOdometer(vehicle.lastOdometer, on: date) {
                    odometerStr = lastOdo.odometerString
                }
                // A two-tank car usually goes on with the tank it filled last.
                usesSecondFuel = (vehicle.fillUps ?? []).filter { $0.unit != .kwh }.max { $0.date < $1.date }?.isSecondFuel ?? false
                // Preselect the vehicle's configured grade; for flex-fuel (which
                // has no configured default) fall back to the last grade used.
                fuelGrade = vehicle.defaultGradeRaw.flatMap { FuelGrade(rawValue: $0) }
                    ?? (vehicle.fillUps ?? [])
                        .sorted { $0.date > $1.date }
                        .filter { !$0.isSecondFuel }
                        .compactMap(\.fuelGrade)
                        .first
                    ?? vehicle.fuelType.defaultGrade
                if fuelGrade == .other { customGradeLabel = vehicle.customGradeLabel ?? "" }
                foreignUnit = Self.foreignUnit(for: logUnit)
                foreignCurrency = vehicle.currency == .usd ? .cad : .usd
                exchangeRateStr = "\(lastExchangeRate)"
            }
            
            locationManager.onLocationUpdate = { loc in
                if isChargeMode {
                    searchNearbyChargers(center: loc.coordinate)
                } else {
                    let request = MKLocalSearch.Request()
                    request.naturalLanguageQuery = stationQuery
                    request.region = MKCoordinateRegion(center: loc.coordinate, latitudinalMeters: 5000, longitudinalMeters: 5000)
                    MKLocalSearch(request: request).start { response, _ in
                        if let items = response?.mapItems {
                            DispatchQueue.main.async {
                                self.nearbyLocations = items.compactMap { item in
                                    guard let name = item.name else { return nil }
                                    return LocationSuggestion(name: name, latitude: item.placemark.coordinate.latitude, longitude: item.placemark.coordinate.longitude, isNearby: true)
                                }
                            }
                        }
                    }
                }
            }
            locationManager.requestLocation()
        }
        .onDisappear {
            endLiveActivity()
        }
    }
    
    private func fieldEdited(_ field: FillUpFocus) {
        if recentEdits.last != field {
            recentEdits.removeAll { $0 == field }
            recentEdits.append(field)
        }
        recalculateFields()
    }
    
    /// Accepts an image dragged in from Photos, Files, or another app's window.
    /// Loading is async since NSItemProvider always is, but the drop itself is
    /// accepted synchronously so the drag doesn't visually bounce back.
    private func handleReceiptDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first, provider.canLoadObject(ofClass: UIImage.self) else { return false }
        _ = provider.loadObject(ofClass: UIImage.self) { image, _ in
            guard let uiImage = image as? UIImage else { return }
            DispatchQueue.main.async { scannedImage = uiImage }
        }
        return true
    }

    private func recalculateFields() {
        let volStr = volumeStr.decimalNormalized
        let pStr = pricePerUnitStr.decimalNormalized
        let tStr = totalCostStr.decimalNormalized
        
        let vol = Double(volStr)
        let price = Double(pStr).map { $0 / priceScale }
        let total = Double(tStr)
        
        var fixedField: FillUpFocus? = nil
        var changingField: FillUpFocus? = nil
        
        if recentEdits.count >= 2 {
            changingField = recentEdits[recentEdits.count - 1]
            fixedField = recentEdits[recentEdits.count - 2]
        } else if recentEdits.count == 1 {
            changingField = recentEdits[0]
            if changingField == .totalCost {
                if price != nil && price! > 0 { fixedField = .price }
                else if vol != nil && vol! > 0 { fixedField = .volume }
            } else if changingField == .volume {
                if price != nil && price! > 0 { fixedField = .price }
                else if total != nil && total! > 0 { fixedField = .totalCost }
            } else if changingField == .price {
                if vol != nil && vol! > 0 { fixedField = .volume }
                else if total != nil && total! > 0 { fixedField = .totalCost }
            }
        }
        
        guard let changing = changingField, let fixed = fixedField else { return }
        
        let targetField: FillUpFocus
        let fields: Set<FillUpFocus> = [.volume, .price, .totalCost]
        targetField = fields.subtracting([changing, fixed]).first!
        
        switch targetField {
        case .volume:
            if let t = total, let p = price, p > 0, t - sessionFeeValue > 0 {
                volumeStr = formatNumber((t - sessionFeeValue) / p)
            } else if (changing == .totalCost && total == nil) || (changing == .price && price == nil) {
                volumeStr = ""
            }
        case .price:
            if let t = total, let v = vol, v > 0 {
                pricePerUnitStr = priceFieldText(max(0, t - sessionFeeValue) / v)
            } else if (changing == .totalCost && total == nil) || (changing == .volume && vol == nil) {
                pricePerUnitStr = ""
            }
        case .totalCost:
            if let v = vol, let p = price {
                totalCostStr = formatNumber(v * p + sessionFeeValue, isCurrency: true)
            } else if (changing == .volume && vol == nil) || (changing == .price && price == nil) {
                totalCostStr = ""
            }
        default: break
        }

        syncLiveActivity()
    }

    private func syncLiveActivity() {
        guard liveActivityEnabled else {
            if liveActivity != nil {
                endLiveActivity()
            }
            return
        }
        let vol = Double(volumeStr.decimalNormalized) ?? 0
        let price = typedPricePerUnit ?? 0
        let total = Double(totalCostStr.decimalNormalized) ?? 0

        guard vol > 0 || price > 0 || total > 0 else { return }

        let unitRaw = isChargeMode ? FuelUnit.kwh.rawValue : logUnit.rawValue

        if liveActivity == nil {
            liveActivity = FuelFillUpActivityManager.start(vehicleName: vehicle.name, unitRaw: unitRaw, currencyRaw: vehicle.currencyRaw)
        }
        if let activity = liveActivity {
            FuelFillUpActivityManager.update(activity, volume: vol, pricePerUnit: price, totalCost: total)
        }
    }

    private func endLiveActivity() {
        let vol = Double(volumeStr.decimalNormalized) ?? 0
        let price = typedPricePerUnit ?? 0
        let total = Double(totalCostStr.decimalNormalized) ?? 0
        FuelFillUpActivityManager.end(liveActivity, volume: vol, pricePerUnit: price, totalCost: total)
        liveActivity = nil
    }
    
    private func formatNumber(_ num: Double, isCurrency: Bool = false) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.maximumFractionDigits = isCurrency ? 2 : 3
        return formatter.string(from: NSNumber(value: num)) ?? ""
    }
    
    private func saveFillUp() {
        var vol = Double(volumeStr.decimalNormalized) ?? 0
        var ppu = typedPricePerUnit ?? 0
        var tc = Double(totalCostStr.decimalNormalized) ?? 0
        let exRate = Double(exchangeRateStr.decimalNormalized) ?? 1.0
        
        // Derive the missing value if the user didn't enter all three.
        // The Total Cost field is the all-in amount paid, so any session fee
        // comes out before the per-kWh price is derived from it.
        let fee = sessionFeeValue
        if tc > 0 {
            let energyCost = max(0, tc - fee)
            if vol > 0 && ppu == 0 { ppu = energyCost / vol }
            else if ppu > 0 && vol == 0 { vol = energyCost / ppu }
        }
        if tc == 0 && vol > 0 && ppu > 0 { tc = vol * ppu + fee }
        
        var finalVol = vol
        var finalPPU = ppu
        var appendedNotes = ""
        
        // If cross border is on, we gracefully convert it down to the vehicle's native units
        // so none of the statistics engines require complex rewriting.
        if isCrossBorder {
            let safeRate = exRate > 0 ? exRate : 1.0
            lastExchangeRate = safeRate
            
            let nativeVol: Double
            if foreignUnit == logUnit {
                nativeVol = vol
            } else if logUnit == .gallons && foreignUnit == .liters {
                nativeVol = vol * 0.264172
            } else if logUnit == .liters && foreignUnit == .gallons {
                nativeVol = vol * 3.78541
            } else {
                nativeVol = vol
            }
            
            let nativeTC = tc / safeRate
            let nativePPU = nativeVol > 0 ? (nativeTC / nativeVol) : 0
            
            appendedNotes = (notes.isEmpty ? "" : "\n\n") + "🌍 " + String(localized: "Cross Border Log:") + "\n• \(vol.formatted()) \(foreignUnit.displayName)\n• \(tc.formatted(.currency(code: foreignCurrency.rawValue)))\n• " + String(localized: "Exchange Rate:") + " \(exRate)"
            
            finalVol = nativeVol
            finalPPU = nativePPU
        }
        
        let odo = enteredOdometer, finalLocationName = locationName.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalNotes = isCrossBorder ? (notes + appendedNotes) : notes
        let finalReceiptData = scannedImage?.jpegData(compressionQuality: 0.7)
        
        // Charging has no fuel grade.
        let finalGrade: FuelGrade? = isChargeMode ? nil : (usesSecondFuel ? vehicle.secondFuel : fuelGrade)
        let trimmedGradeLabel = customGradeLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalGradeLabel: String? = (finalGrade == .other && !trimmedGradeLabel.isEmpty) ? trimmedGradeLabel : nil

        // Which plan (if any) this charge's price came from, for the detail view.
        var savedPlanName: String? = nil
        var savedOffPeakKWh: Double? = nil
        if let plan = selectedRatePlan {
            if planPriceOverridden {
                if let existing = editingFillUp, existing.ratePlanName == plan.name {
                    savedPlanName = existing.ratePlanName
                    savedOffPeakKWh = existing.offPeakKWh
                }
            } else if let breakdown = planBreakdown {
                savedPlanName = plan.name
                savedOffPeakKWh = plan.kind == .timeOfUse ? breakdown.offPeakKWh : nil
            }
        }

        if let f = editingFillUp {
            f.ratePlanName = savedPlanName
            f.offPeakKWh = savedOffPeakKWh
            f.date = date; f.odometer = odo; f.volume = finalVol; f.pricePerUnit = finalPPU; f.isFullTank = isChargeMode ? true : isFullTank; f.missedPrevious = missedPrevious; f.notes = finalNotes; f.receiptData = finalReceiptData; f.pdfData = pdfData
            // The unit stays as logged unless the fill-up moved to the other tank.
            if !isChargeMode, f.isSecondFuel != usesSecondFuel { f.unit = logUnit }
            f.fuelGrade = finalGrade
            f.customGradeLabel = finalGradeLabel
            f.chargerType = isChargeMode ? chargerType : nil
            f.startSoC = isChargeMode ? startSoCValue : nil
            f.endSoC = isChargeMode ? endSoCValue : nil
            f.durationMinutes = isChargeMode ? durationMinutesValue : nil
            f.sessionFee = (isChargeMode && fee > 0) ? fee : nil
            // Point this fill-up at the right station rather than editing the
            // station itself. GasLocation is shared by every log that used it, so
            // renaming it in place renamed all of them - log Costco then Chevron,
            // and both rows read Chevron.
            f.location = resolveLocation(named: finalLocationName, latitude: latitude, longitude: longitude)
        } else {
            let newLoc = resolveLocation(named: finalLocationName, latitude: latitude, longitude: longitude)
            let newFillUp = FillUp(date: date, odometer: odo, volume: finalVol, pricePerUnit: finalPPU, isFullTank: isChargeMode ? true : isFullTank, notes: finalNotes, unit: isChargeMode ? .kwh : logUnit, grade: finalGrade, vehicle: vehicle, location: newLoc, receiptData: finalReceiptData, chargerType: isChargeMode ? chargerType : nil, startSoC: isChargeMode ? startSoCValue : nil, endSoC: isChargeMode ? endSoCValue : nil, durationMinutes: isChargeMode ? durationMinutesValue : nil, sessionFee: (isChargeMode && fee > 0) ? fee : nil, ratePlanName: savedPlanName, offPeakKWh: savedOffPeakKWh)
            newFillUp.customGradeLabel = finalGradeLabel
            newFillUp.missedPrevious = missedPrevious
            newFillUp.pdfData = pdfData
            modelContext.insert(newFillUp)
            if vehicle.fillUps == nil { vehicle.fillUps = [] }
            vehicle.fillUps?.append(newFillUp)
            IntentDonations.fillUpLogged(newFillUp, vehicle: vehicle)
        }
        
        // Force UI update
        let temp = vehicle.fuelUnitRaw
        vehicle.fuelUnitRaw = ""
        vehicle.fuelUnitRaw = temp
        
        try? modelContext.save()
        if UserDefaults.standard.bool(forKey: "smartRemindersEnabled") {
            SmartRemindersManager.shared.updateReminders(for: vehicle)
        }
        endLiveActivity()
        Haptics.success()
        dismiss()
    }
    
    private func resolveLocation(named name: String, latitude: Double, longitude: Double) -> GasLocation? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || latitude != 0 else { return nil }
        let (lat, lon) = coordinatesForSaving(latitude: latitude, longitude: longitude)
        // Only stations in the vehicle's share zone; see FamilySharing.
        let candidates = FamilySharing.shared.compatibleLocations(for: vehicle, from: (try? modelContext.fetch(GasLocation.self)) ?? [])
        if let existing = GasLocation.matching(name: trimmed, latitude: lat, longitude: lon, in: candidates) { return existing }
        let loc = GasLocation(name: trimmed, latitude: lat, longitude: lon)
        modelContext.insert(loc, alongside: vehicle)
        return loc
    }

    /// Coordinates are only captured when a suggestion is tapped, so a station
    /// name typed by hand was stored at 0,0 and never drew a pin. Falls back to
    /// where the device is now.
    ///
    /// Only for a log dated today: backdating an entry and typing a name would
    /// otherwise pin it wherever the user happens to be, which is worse than no
    /// pin at all. An explicitly chosen suggestion always wins.
    private func coordinatesForSaving(latitude: Double, longitude: Double) -> (Double, Double) {
        guard latitude == 0, longitude == 0,
              Calendar.current.isDateInToday(date),
              let here = locationManager.location else { return (latitude, longitude) }
        return (here.coordinate.latitude, here.coordinate.longitude)
    }
    
    private func searchNearbyChargers(center: CLLocationCoordinate2D) {
        let isTesla = vehicle.make.localizedLowercase.contains("tesla")
        let queries: [String] = isTesla
            ? ["Tesla Supercharger", "EVgo", "Electrify America", "EV Fast Charger"]
            : ["EVgo", "Electrify America", "Tesla Supercharger", "EV Fast Charger"]
        searchNearby(queries: queries, center: center, pointOfInterestFilter: MKPointOfInterestFilter(including: [.evCharger]))
    }

    private func searchNearby(queries: [String], center: CLLocationCoordinate2D, pointOfInterestFilter: MKPointOfInterestFilter? = nil) {
        let region = MKCoordinateRegion(center: center, latitudinalMeters: 5000, longitudinalMeters: 5000)
        let lock = NSLock()
        var results: [LocationSuggestion] = []
        var seen = Set<String>()
        let group = DispatchGroup()
        
        for query in queries {
            group.enter()
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = query
            request.region = region
            if let pointOfInterestFilter {
                request.pointOfInterestFilter = pointOfInterestFilter
            }
            MKLocalSearch(request: request).start { response, _ in
                defer { group.leave() }
                guard let items = response?.mapItems else { return }
                for item in items {
                    guard let name = item.name else { continue }
                    lock.lock()
                    defer { lock.unlock() }
                    if seen.insert(name.localizedLowercase).inserted {
                        results.append(LocationSuggestion(name: name, latitude: item.placemark.coordinate.latitude, longitude: item.placemark.coordinate.longitude, isNearby: true))
                    }
                }
            }
        }
        
        group.notify(queue: .main) {
            self.nearbyLocations = results
        }
    }
}
