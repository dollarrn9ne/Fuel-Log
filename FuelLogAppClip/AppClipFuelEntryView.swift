import SwiftUI
import CoreData
import CoreLocation
import FuelLogShared

/// One-shot "where am I" for the clip, so a borrower's entry can carry
/// coordinates and draw a pin on the owner's map. Asks for when-in-use
/// permission the first time; a refusal just means no coordinates.
@Observable
@MainActor
final class ClipLocationProvider: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private(set) var location: CLLocation?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    func start() {
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways: manager.requestLocation()
        default: break
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            if status == .authorizedWhenInUse || status == .authorizedAlways { self.manager.requestLocation() }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let last = locations.last else { return }
        Task { @MainActor in self.location = last }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}

// MARK: - App Clip Invocation Prefill
// Lives in this file because the full app compiles it too (it shows the same
// borrower form when a share link opens the app instead of the clip).

/// Values parsed from the App Clip invocation URL query, e.g.
/// `https://inputfuellog.app/?vehicle=My%20Civic&station=Shell&price=3.59`.
/// All fields are optional; the initializer returns nil when the URL carries
/// nothing useful, so the clip falls back to its plain vehicle-list experience.
struct AppClipPrefill {
    var vehicleToken: String?
    var station: String?
    var volume: Double?
    var price: Double?
    var odometer: Double?
    var notes: String?

    init?(url: URL) {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let items = components.queryItems ?? []
        func value(_ name: String) -> String? {
            let raw = items.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.value
            let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines)
            return (trimmed?.isEmpty == false) ? trimmed : nil
        }
        func number(_ name: String) -> Double? {
            value(name).flatMap { Double($0.decimalNormalized) }
        }

        vehicleToken = value("vehicle")
        station = value("station")
        notes = value("notes")
        volume = number("volume")
        price = number("price")
        odometer = number("odometer")

        if vehicleToken == nil && station == nil && notes == nil
            && volume == nil && price == nil && odometer == nil {
            return nil
        }
    }
}

struct AppClipFuelEntryView: View {
    @Environment(\.managedObjectContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    /// How this entry is being logged.
    enum Mode {
        /// Logging into the local store for one of the user's own vehicles.
        case local(Vehicle)
        /// Logging on behalf of a shared vehicle (borrowed car). The fill-up is
        /// submitted to the owner's account via the public-database relay.
        case shared(SharedVehicleDescriptor)
    }

    private let mode: Mode

    @State private var date: Date = .now
    @State private var odometerStr: String = ""
    @State private var volumeStr: String = ""
    @State private var pricePerUnitStr: String = ""
    @State private var totalCostStr: String = ""
    /// Which of volume, price and total the person is typing in, and the order
    /// they were last edited, so the third value can be filled in for them.
    private enum AmountField: Hashable { case volume, price, total }
    @FocusState private var amountFocus: AmountField?
    @State private var recentAmountEdits: [AmountField] = []
    @State private var isFullTank: Bool = true
    @State private var notes: String = ""
    @State private var locationName: String = ""
    // Charging session details - own electric vehicles only; the shared-vehicle
    // relay has no fields for them.
    @State private var chargerType: ChargerType?
    @State private var startSoCStr: String = ""
    @State private var endSoCStr: String = ""
    @State private var hoursStr: String = ""
    @State private var minutesStr: String = ""
    @State private var sessionFeeStr: String = ""

    @State private var isSubmitting = false
    @State private var submitError: String?
    @State private var didSubmitShared = false

    /// What went in the tank. Preselected from the vehicle's default grade
    /// (own vehicle) or the one the owner put in the share link.
    @State private var grade: FuelGrade?
    /// Shared mode only: who's logging, remembered for next time.
    @State private var loggedBy: String = UserDefaults.standard.string(forKey: Self.loggedByKey) ?? ""
    @State private var locationProvider = ClipLocationProvider()
    private static let loggedByKey = "borrowerName"

    init(vehicle: Vehicle, prefill: AppClipPrefill? = nil) {
        self.mode = .local(vehicle)
        _grade = State(initialValue: vehicle.fuelType == .electric ? nil : vehicle.defaultFuelGrade)
        _volumeStr = State(initialValue: prefill?.volume.map(Self.numberString) ?? "")
        _pricePerUnitStr = State(initialValue: prefill?.price.map(Self.numberString) ?? "")
        _odometerStr = State(initialValue: prefill?.odometer.map(Self.numberString) ?? "")
        _notes = State(initialValue: prefill?.notes ?? "")
        _locationName = State(initialValue: prefill?.station ?? "")
    }

    init(descriptor: SharedVehicleDescriptor) {
        self.mode = .shared(descriptor)
        _grade = State(initialValue: descriptor.isElectric ? nil : descriptor.defaultGradeRaw.flatMap { FuelGrade(rawValue: $0) })
    }

    /// Compact numeric string (no trailing ".0") for seeding text fields.
    private nonisolated static func numberString(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(value)
    }

    // MARK: - Mode-derived display

    private var isElectric: Bool {
        switch mode {
        case .local(let v): return v.fuelType == .electric
        case .shared(let d): return d.isElectric
        }
    }

    private var fuelUnitLabel: String {
        switch mode {
        case .local(let v): return v.fuelUnit.displayName
        case .shared(let d): return FuelUnit(rawValue: d.fuelUnitRaw)?.displayName ?? d.fuelUnitRaw
        }
    }

    private var currencyLabel: String {
        switch mode {
        case .local(let v): return v.currency.rawValue
        case .shared(let d): return d.currencyRaw
        }
    }

    private var modelFuelUnit: FuelUnit {
        switch mode {
        case .local(let v): return v.fuelUnit
        case .shared(let d): return d.fuelUnit
        }
    }

    /// Charging details are stored on the device, so they're only offered when
    /// logging for the user's own electric vehicle.
    private var showsChargingSession: Bool {
        if case .local(let v) = mode { return v.fuelType == .electric }
        return false
    }

    private var sessionFeeApplies: Bool { showsChargingSession && chargerType != .home }

    private var sessionFeeValue: Double {
        guard sessionFeeApplies else { return 0 }
        return max(0, Double(sessionFeeStr.decimalNormalized) ?? 0)
    }

    private var durationMinutesValue: Int? {
        let total = max(0, Int(hoursStr) ?? 0) * 60 + max(0, Int(minutesStr) ?? 0)
        return total > 0 ? total : nil
    }

    /// Battery percentages, clamped to a real 0-100 range.
    private func parsedSoC(_ text: String) -> Double? {
        guard let value = Double(text.decimalNormalized) else { return nil }
        return min(max(value, 0), 100)
    }

    /// Notice under the Full Tank switch when the amount is far below what the
    /// vehicle usually takes - same rule as the main app's Log Fuel form. Only
    /// for the user's own vehicles: a shared vehicle has no history here.
    private var smallFullTankWarning: String? {
        guard case .local(let vehicle) = mode, !isElectric, isFullTank,
              let vol = Double(volumeStr.decimalNormalized),
              vehicle.isSuspiciouslySmallFullTank(volume: vol),
              let usual = vehicle.usualFullTankVolume() else { return nil }
        return String(format: String(localized: "%.1f %@ is much less than this vehicle's usual full tank (about %.1f). If you didn't fill it all the way, mark it as a partial fill so MPG isn't thrown off."), locale: .current, vol, vehicle.fuelUnit.rawValue.lowercased(), usual)
    }

    private var navigationTitleText: Text { isElectric ? Text("Log Charge") : Text("Log Fuel") }

    private var isFormValid: Bool {
        let filled = [volumeStr, pricePerUnitStr, totalCostStr].filter { !$0.isEmpty }.count
        return filled >= 2
    }

    var body: some View {
        if didSubmitShared {
            submittedConfirmationView
        } else {
            entryForm
        }
    }

    private var submittedConfirmationView: some View {
        ContentUnavailableView {
            Label("Fill-Up Sent", systemImage: "checkmark.circle.fill")
        } description: {
            Text("This fill-up has been sent to the owner's account.")
        } actions: {
            Button("Done") { dismiss() }
                .buttonStyle(.borderedProminent)
        }
    }

    private var entryForm: some View {
        Form {
            if case .shared(let descriptor) = mode {
                Section {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Logging for \(descriptor.name).")
                            Text("This fill-up will be sent to the owner.")
                        }
                    } icon: {
                        Image(systemName: "person.crop.circle.badge.checkmark")
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }
                HStack {
                    Text("Your Name")
                    TextField("Optional", text: $loggedBy)
                        .multilineTextAlignment(.trailing)
                        .textContentType(.givenName)
                        .textInputAutocapitalization(.words)
                }
            }

            Section("General Info") {
                DatePicker("Date", selection: $date)
                HStack {
                    Text("Odometer")
                    TextField("0000", text: $odometerStr)
                        .multilineTextAlignment(.trailing)
                        .keyboardType(.decimalPad)
                }
                HStack {
                    Text("Location")
                    TextField("ex. Costco Gas - Roseville", text: $locationName)
                        .multilineTextAlignment(.trailing)
                }
            }

            // Two whole keys so every language gets a translated header (no English word interpolated).
            Section {
                HStack {
                    Text("Volume (\(fuelUnitLabel))")
                    TextField("0.0", text: $volumeStr)
                        .multilineTextAlignment(.trailing)
                        .keyboardType(.decimalPad)
                        .focused($amountFocus, equals: .volume)
                }
                HStack {
                    Text("Price / \(fuelUnitLabel)")
                    TextField("0.00", text: $pricePerUnitStr)
                        .multilineTextAlignment(.trailing)
                        .keyboardType(.decimalPad)
                        .focused($amountFocus, equals: .price)
                }
                HStack {
                    Text("Total Cost (\(currencyLabel))")
                    TextField("0.00", text: $totalCostStr)
                        .multilineTextAlignment(.trailing)
                        .keyboardType(.decimalPad)
                        .focused($amountFocus, equals: .total)
                }
                if !isElectric {
                    Picker("Grade", selection: $grade) {
                        Text("Not Recorded").tag(nil as FuelGrade?)
                        ForEach(FuelGrade.allCases) { g in
                            Text(g.displayName).tag(g as FuelGrade?)
                        }
                    }
                    Toggle("Full Tank", isOn: $isFullTank)
                    if let warning = smallFullTankWarning {
                        VStack(alignment: .leading, spacing: 8) {
                            Label(warning, systemImage: "exclamationmark.triangle.fill")
                                .font(.footnote)
                                .foregroundStyle(.orange)
                            Button("Mark as Partial Fill") { isFullTank = false }
                                .font(.footnote.weight(.semibold))
                                .buttonStyle(.borderless)
                        }
                    }
                }
            } header: {
                isElectric ? Text("Charge Details") : Text("Fuel Details")
            }

            if showsChargingSession {
                Section("Charging Session") {
                    Picker("Charger Type", selection: $chargerType) {
                        Text("Not Recorded").tag(nil as ChargerType?)
                        ForEach(ChargerType.allCases) { type in
                            Label { Text(type.displayName) } icon: { Image(systemName: type.systemImage) }.tag(type as ChargerType?)
                        }
                    }
                    HStack {
                        Text("Battery Start (%)")
                        TextField("e.g., 20", text: $startSoCStr)
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.decimalPad)
                    }
                    HStack {
                        Text("Battery End (%)")
                        TextField("e.g., 80", text: $endSoCStr)
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.decimalPad)
                    }
                    HStack {
                        Text("Hours")
                        TextField("0", text: $hoursStr)
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.numberPad)
                    }
                    HStack {
                        Text("Minutes")
                        TextField("0", text: $minutesStr)
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.numberPad)
                    }
                    if sessionFeeApplies {
                        HStack {
                            Text("Session Fee (\(currencyLabel))")
                            TextField("0.00", text: $sessionFeeStr)
                                .multilineTextAlignment(.trailing)
                                .keyboardType(.decimalPad)
                        }
                    }
                    if let vol = Double(volumeStr.decimalNormalized),
                       let minutes = durationMinutesValue,
                       let kw = FillUp.averageChargingKW(kWh: vol, minutes: minutes) {
                        LabeledContent("Average Speed", value: String(format: "%.1f kW", locale: .current, kw))
                    }
                }
            }

            Section("Notes") {
                TextEditor(text: $notes)
                    .frame(minHeight: 60)
            }
        }
        .navigationTitle(navigationTitleText)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
                    .disabled(isSubmitting)
            }
            ToolbarItem(placement: .confirmationAction) {
                if isSubmitting {
                    ProgressView()
                } else {
                    Button("Save") { save() }
                        .disabled(!isFormValid)
                }
            }
        }
        .onAppear { locationProvider.start() }
        .onChange(of: volumeStr) { _, _ in amountEdited(.volume) }
        .onChange(of: pricePerUnitStr) { _, _ in amountEdited(.price) }
        .onChange(of: totalCostStr) { _, _ in amountEdited(.total) }
        .onChange(of: sessionFeeStr) { _, _ in recalculate() }
        .alert("Couldn’t Submit", isPresented: Binding(
            get: { submitError != nil },
            set: { if !$0 { submitError = nil } }
        )) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(submitError ?? "")
        }
    }

    /// Only typing counts as an edit; a value this form filled in itself
    /// arrives while another field has focus and is ignored.
    private func amountEdited(_ field: AmountField) {
        guard amountFocus == field else { return }
        if recentAmountEdits.last != field {
            recentAmountEdits.removeAll { $0 == field }
            recentAmountEdits.append(field)
        }
        recalculate()
    }

    /// Fills in whichever of volume, price and total was not typed most
    /// recently, the same way the full Log Fuel form does.
    private func recalculate() {
        let vol = Double(volumeStr.decimalNormalized).flatMap { $0 > 0 ? $0 : nil }
        let ppu = Double(pricePerUnitStr.decimalNormalized).flatMap { $0 > 0 ? $0 : nil }
        let total = Double(totalCostStr.decimalNormalized).flatMap { $0 > 0 ? $0 : nil }

        guard let changing = recentAmountEdits.last else { return }
        let fixed: AmountField
        if recentAmountEdits.count >= 2 {
            fixed = recentAmountEdits[recentAmountEdits.count - 2]
        } else {
            // First field typed: pair it with a value that is already there
            // (for example a prefilled price), preferring price, then volume.
            let present: [AmountField] = [ppu != nil ? .price : nil, vol != nil ? .volume : nil, total != nil ? .total : nil]
                .compactMap { $0 }
                .filter { $0 != changing }
            guard let first = present.first else { return }
            fixed = first
        }

        let all: Set<AmountField> = [.volume, .price, .total]
        guard let target = all.subtracting([changing, fixed]).first else { return }

        switch target {
        case .total:
            if let v = vol, let p = ppu {
                totalCostStr = String(format: "%.2f", v * p + sessionFeeValue)
            } else {
                totalCostStr = ""
            }
        case .volume:
            if let t = total, let p = ppu, t - sessionFeeValue > 0 {
                volumeStr = String(format: "%.3f", (t - sessionFeeValue) / p)
            } else {
                volumeStr = ""
            }
        case .price:
            if let t = total, let v = vol {
                pricePerUnitStr = String(format: "%.3f", max(0, t - sessionFeeValue) / v)
            } else {
                pricePerUnitStr = ""
            }
        }
    }

    // MARK: - Save

    /// The user-entered values, normalized (deriving volume or price from the
    /// total when one is omitted). Returns nil when there isn't enough to log.
    private func normalizedValues() -> (volume: Double, pricePerUnit: Double, odometer: Double?, notes: String, station: String)? {
        var vol = Double(volumeStr.decimalNormalized) ?? 0
        var ppu = Double(pricePerUnitStr.decimalNormalized) ?? 0
        let tc = Double(totalCostStr.decimalNormalized) ?? 0

        // Total is all-in; the price per unit excludes any session fee.
        let net = max(0, tc - sessionFeeValue)
        if tc > 0 {
            if vol > 0 && ppu == 0 { ppu = net / vol }
            else if ppu > 0 && vol == 0 { vol = net / ppu }
        }

        guard vol > 0 else { return nil }

        let odo = Double(odometerStr.odometerNormalized)
        let finalNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let station = locationName.trimmingCharacters(in: .whitespacesAndNewlines)
        return (vol, ppu, odo, finalNotes, station)
    }

    private func save() {
        guard let values = normalizedValues() else { return }
        switch mode {
        case .local(let vehicle):
            saveLocal(vehicle: vehicle, values: values)
        case .shared(let descriptor):
            submitShared(descriptor: descriptor, values: values)
        }
    }

    private func saveLocal(vehicle: Vehicle, values: (volume: Double, pricePerUnit: Double, odometer: Double?, notes: String, station: String)) {
        var location: GasLocation? = nil
        if !values.station.isEmpty {
            let newLocation = GasLocation(name: values.station, latitude: 0, longitude: 0)
            modelContext.insert(newLocation)
            location = newLocation
        }

        let fillUp = FillUp(
            date: date,
            odometer: values.odometer,
            volume: values.volume,
            pricePerUnit: values.pricePerUnit,
            isFullTank: isElectric ? true : isFullTank,
            notes: values.notes,
            unit: modelFuelUnit,
            grade: isElectric ? nil : grade,
            vehicle: vehicle,
            location: location,
            receiptData: nil,
            chargerType: showsChargingSession ? chargerType : nil,
            startSoC: showsChargingSession ? parsedSoC(startSoCStr) : nil,
            endSoC: showsChargingSession ? parsedSoC(endSoCStr) : nil,
            durationMinutes: showsChargingSession ? durationMinutesValue : nil,
            sessionFee: sessionFeeValue > 0 ? sessionFeeValue : nil
        )
        modelContext.insert(fillUp)
        if vehicle.fillUps == nil { vehicle.fillUps = [] }
        vehicle.fillUps?.append(fillUp)

        try? modelContext.save()
        dismiss()
    }

    /// Submits the fill-up to the owner's account via the public-database relay.
    private func submitShared(descriptor: SharedVehicleDescriptor, values: (volume: Double, pricePerUnit: Double, odometer: Double?, notes: String, station: String)) {
        isSubmitting = true
        let name = loggedBy.trimmingCharacters(in: .whitespacesAndNewlines)
        UserDefaults.standard.set(name, forKey: Self.loggedByKey)
        // Coordinates only for an entry dated today - the same rule as the
        // main app's Log Fuel form, since a backdated entry pinned to wherever
        // the borrower is now would be worse than no pin.
        let fix = Calendar.current.isDateInToday(date) ? locationProvider.location : nil
        let payload = FuelSubmissionPayload(
            token: descriptor.token,
            vehicleID: descriptor.vehicleID,
            date: date,
            odometer: values.odometer,
            volume: values.volume,
            pricePerUnit: values.pricePerUnit,
            isFullTank: isElectric ? true : isFullTank,
            unitRaw: descriptor.fuelUnitRaw,
            notes: values.notes,
            locationName: values.station,
            gradeRaw: isElectric ? nil : grade?.rawValue,
            loggedBy: name.isEmpty ? nil : name,
            latitude: fix?.coordinate.latitude,
            longitude: fix?.coordinate.longitude
        )
        Task {
            do {
                var request = URLRequest(url: SharedLogging.relayEndpointURL)
                request.httpMethod = "POST"
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.setValue(SharedLogging.relayClientSecret, forHTTPHeaderField: "X-Fuel-Log-Client-Secret")
                if let environment = SharedLogging.relayEnvironmentValue {
                    request.setValue(environment, forHTTPHeaderField: SharedLogging.relayEnvironmentHeader)
                }
                request.httpBody = try JSONSerialization.data(withJSONObject: payload.makeRelayJSON(sealed: descriptor.isSealed))

                let (data, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                    let detail = String(data: data, encoding: .utf8) ?? String(localized: "unknown error")
                    throw URLError(.badServerResponse, userInfo: [NSLocalizedDescriptionKey: detail])
                }

                await MainActor.run {
                    isSubmitting = false
                    didSubmitShared = true
                }
            } catch {
                await MainActor.run {
                    isSubmitting = false
                    submitError = String(localized: "Your fill-up couldn’t be sent. Make sure you’re connected to the internet, then try again.\n\n(\(error.localizedDescription))")
                }
            }
        }
    }
}
