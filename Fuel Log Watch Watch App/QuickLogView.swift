//
//  QuickLogView.swift
//  Fuel Log Watch Watch App
//
//  Log a fill-up or a charge from the wrist. Amount and price start from the
//  last log and are nudged with the Digital Crown; the station is picked up
//  from GPS when the watch is at one the log already knows.
//

import SwiftUI
import CoreData
import CoreLocation
import WatchKit
import FuelLogShared

struct QuickLogView: View {
    enum Mode {
        case fuel
        case charge
    }

    @ObservedObject var vehicle: Vehicle
    let mode: Mode
    /// A finished charging session to log; fills in energy, price, charger,
    /// battery levels, duration and start time.
    var session: ChargingSession?
    /// Runs after a successful save, before the screen closes.
    var onSaved: (() -> Void)?
    /// Shown as a Discard button when set (a finished session can be dropped).
    var onDiscard: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var volume: Double
    @State private var pricePerUnit: Double
    @State private var isFullTank = true
    /// Filling the LPG or natural gas tank of a two-tank car.
    @State private var usesSecondFuel = false
    @State private var chargerType: ChargerType = .home
    @State private var odometerText = ""
    @State private var station: StationChoice = .none
    /// True once the user picks a station, so a late GPS fix can't override it.
    @State private var stationPickedByHand = false
    @State private var locationProvider = WatchLocationProvider()
    @State private var saveFailed = false

    init(vehicle: Vehicle, mode: Mode, session: ChargingSession? = nil, onSaved: (() -> Void)? = nil, onDiscard: (() -> Void)? = nil) {
        self.vehicle = vehicle
        self.mode = mode
        self.session = session
        self.onSaved = onSaved
        self.onDiscard = onDiscard
        let isCharge = mode == .charge
        let logged = (vehicle.fillUps ?? [])
            .filter { ($0.unit == .kwh) == isCharge && $0.volume > 0 }
            .sorted { FillUp.isEarlier($1, $0) }
        // Goes on with the tank that was filled last.
        let secondFuel = !isCharge && logged.first?.isSecondFuel == true
        _usesSecondFuel = State(initialValue: secondFuel)
        let previous = logged.filter { $0.isSecondFuel == secondFuel }
        let usualVolume = isCharge ? nil : vehicle.usualFullTankVolume(secondFuel: secondFuel)
        _volume = State(initialValue: Self.rounded(usualVolume ?? previous.first?.volume ?? (isCharge ? 30 : 10), step: 0.1))
        let priceStep = Self.priceDigits(for: vehicle.currencyRaw).step
        _pricePerUnit = State(initialValue: Self.rounded(previous.first?.pricePerUnit ?? (isCharge ? 0.15 : 3.50), step: priceStep))
        if isCharge, let lastType = previous.first?.chargerType {
            _chargerType = State(initialValue: lastType)
        }
        if let session {
            let estimate = session.estimate()
            if let kWh = estimate.kWh, kWh > 0 { _volume = State(initialValue: Self.rounded(kWh, step: 0.1)) }
            if let price = session.pricePerKWh { _pricePerUnit = State(initialValue: Self.rounded(price, step: priceStep)) }
            if let type = session.chargerType { _chargerType = State(initialValue: type) }
        }
    }

    private var unit: FuelUnit { mode == .charge ? .kwh : (usesSecondFuel ? vehicle.secondFuelUnit : vehicle.fuelUnit) }
    private var priceDigits: (step: Double, fractionDigits: Int) { Self.priceDigits(for: vehicle.currencyRaw) }

    /// One crown click moves the price by the currency's smallest unit:
    /// 0.01 for dollars and euros, 1 for yen or won, which have no minor
    /// unit (0.01 steps made a ¥170 price take thousands of clicks).
    static func priceDigits(for currencyCode: String) -> (step: Double, fractionDigits: Int) {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = currencyCode
        let digits = min(max(formatter.maximumFractionDigits, 0), 3)
        return (pow(10, -Double(digits)), digits)
    }
    private var total: Double { volume * pricePerUnit }
    private var lastOdometer: Double? {
        vehicle.dashboardOdometer((vehicle.fillUps ?? []).compactMap(\.odometer).max(), on: .now)
    }
    private var enteredOdometer: Double? {
        Double(odometerText.odometerNormalized)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                if mode == .fuel, let second = vehicle.secondFuel {
                    Picker("Tank", selection: $usesSecondFuel) {
                        Text(vehicle.fuelType.displayName).tag(false)
                        Text(second.displayName).tag(true)
                    }
                    .pickerStyle(.navigationLink)
                    .onChange(of: usesSecondFuel) { suggestAmounts() }
                }
                CrownNumberField(
                    title: "Price",
                    unitLabel: unit == .kwh ? "/kWh" : "",
                    value: $pricePerUnit,
                    step: priceDigits.step,
                    // Wide enough for yen and rupee prices (hydrogen in Japan
                    // is around ¥2,000/kg); the crown clamps to this range.
                    range: 0...5_000,
                    fractionDigits: priceDigits.fractionDigits,
                    focusesOnAppear: true
                )

                CrownNumberField(
                    title: unit == .kwh ? "Energy" : (unit == .kilograms ? "Kilograms" : (unit == .cubicMeters ? "Cubic Meters" : (unit == .liters ? "Liters" : "Gallons"))),
                    unitLabel: unit == .kwh ? unit.displayName : "",
                    value: $volume,
                    step: 0.1,
                    range: 0...(unit == .kwh ? 200 : 300),
                    fractionDigits: 1
                )
                HStack {
                    Text("Total")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(total, format: .currency(code: vehicle.currencyRaw))
                        .font(.title3.weight(.bold))
                        .monospacedDigit()
                }
                .accessibilityElement(children: .combine)
                .padding(.horizontal, 10)

                if mode == .fuel {
                    Toggle("Full Tank", isOn: $isFullTank)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                } else {
                    NavigationLink {
                        ChargerTypePicker(selection: $chargerType)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: chargerType.systemImage)
                                .foregroundStyle(.tint)
                                .frame(width: 22)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Charger")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                Text(chargerType.displayName)
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .modifier(FormRowStyle())
                        .accessibilityElement(children: .combine)
                    }
                    .buttonStyle(.plain)
                }

                VStack(alignment: .leading, spacing: 2) {
                    TextField("Odometer", text: $odometerText)
                    if let lastOdometer {
                        Text("Last \(lastOdometer, format: .number.precision(.fractionLength(0)))")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 10)
                    }
                }
                if let entered = enteredOdometer, let lastOdometer, entered < lastOdometer {
                    Text("That's lower than the last reading.")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }

                NavigationLink {
                    StationPickerView(vehicle: vehicle, location: locationProvider.location, choice: pickedStation)
                } label: {
                    locationRow
                        .modifier(FormRowStyle())
                }
                .buttonStyle(.plain)

                Button(action: save) {
                    Label("Save", systemImage: "checkmark")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .disabled(volume <= 0)
                .padding(.top, 4)

                if let onDiscard {
                    Button("Discard", role: .destructive) {
                        onDiscard()
                        dismiss()
                    }
                    .buttonStyle(.borderless)
                    .frame(maxWidth: .infinity)
                }
            }
        }
        // Short titles: "Log Fuel" and friends clip in the 40 mm title bar once translated.
        .navigationTitle(mode == .charge ? Text("Charge") : Text("Fuel"))
        .navigationBarTitleDisplayMode(.inline)
        .tint(mode == .charge ? .green : .blue)
        .onAppear { locationProvider.locate() }
        .onDisappear { locationProvider.stop() }
        .onChange(of: locationProvider.location) { _, location in
            guard !stationPickedByHand, let location else { return }
            // A home charge isn't at a station; don't pin it to the one next door.
            if mode == .charge && chargerType == .home { return }
            if let match = WatchStations.nearest(to: location, in: WatchStations.candidates(for: vehicle)) {
                station = .existing(match.objectID)
            }
        }
        .alert("Couldn't Save", isPresented: $saveFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Try again, or log it on your iPhone.")
        }
    }

    /// Binds the picker to `station` and remembers that the user chose.
    private var pickedStation: Binding<StationChoice> {
        Binding {
            station
        } set: { newValue in
            station = newValue
            stationPickedByHand = true
        }
    }

    @ViewBuilder
    private var locationRow: some View {
        HStack(spacing: 6) {
            Image(systemName: locationIcon)
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("Location")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text(locationSummary)
                    .foregroundStyle(.primary)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private var locationIcon: String {
        switch station {
        case .existing: return "mappin.circle.fill"
        case .new: return "mappin.and.ellipse"
        case .none: return locationProvider.state == .locating ? "location" : "location.slash"
        }
    }

    private var locationSummary: String {
        switch station {
        case .existing(let id):
            let name = (try? vehicle.managedObjectContext?.existingObject(with: id) as? GasLocation)?.name ?? ""
            return name.isEmpty ? String(localized: "Unnamed Stop") : name
        case .new(let name, _, _):
            return name.isEmpty ? String(localized: "New Stop") : name
        case .none:
            switch locationProvider.state {
            case .idle, .locating: return String(localized: "Finding you…")
            case .located: return String(localized: "Choose a station")
            case .unavailable: return String(localized: "None")
            }
        }
    }

    // MARK: - Saving

    private func save() {
        guard let context = vehicle.managedObjectContext else { saveFailed = true; return }
        let gasLocation: GasLocation?
        switch station {
        case .none:
            gasLocation = nil
        case .existing(let id):
            gasLocation = try? context.existingObject(with: id) as? GasLocation
        case .new(let name, let latitude, let longitude):
            // Reuse a station saved since the picker opened, as the iPhone does.
            if let match = GasLocation.matching(name: name, latitude: latitude, longitude: longitude, in: WatchStations.candidates(for: vehicle)) {
                gasLocation = match
            } else {
                let created = GasLocation(name: name, latitude: latitude, longitude: longitude)
                context.insert(created, alongside: vehicle)
                gasLocation = created
            }
        }

        let isCharge = mode == .charge
        let estimate = session?.estimate()
        let fill = FillUp(
            date: session?.startDate ?? .now,
            odometer: vehicle.totalOdometer(enteredOdometer, on: session?.startDate ?? .now),
            volume: volume,
            pricePerUnit: pricePerUnit,
            isFullTank: isCharge ? true : isFullTank,
            unit: unit,
            grade: isCharge ? nil : (usesSecondFuel ? vehicle.secondFuel : vehicle.defaultFuelGrade),
            vehicle: vehicle,
            location: gasLocation,
            chargerType: isCharge ? chargerType : nil,
            startSoC: session?.startSoC,
            endSoC: estimate?.stateOfCharge.map { ($0 * 10).rounded() / 10 },
            durationMinutes: estimate?.elapsedMinutes
        )
        context.insert(fill, alongside: vehicle)

        do {
            try context.save()
            WKInterfaceDevice.current().play(.success)
            onSaved?()
            dismiss()
        } catch {
            context.rollback()
            saveFailed = true
        }
    }

    /// The usual size and last price of the tank just picked.
    private func suggestAmounts() {
        let last = (vehicle.fillUps ?? []).filter { $0.unit != .kwh && $0.volume > 0 && $0.isSecondFuel == usesSecondFuel }.max(by: FillUp.isEarlier)
        if let usual = vehicle.usualFullTankVolume(secondFuel: usesSecondFuel) ?? last?.volume { volume = Self.rounded(usual, step: 0.1) }
        if let last { pricePerUnit = Self.rounded(last.pricePerUnit, step: priceDigits.step) }
    }

    private static func rounded(_ value: Double, step: Double) -> Double {
        (value / step).rounded() * step
    }
}

/// The dark rounded row every Quick Log field sits in.
struct FormRowStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// Home, public Level 2 or DC fast, as a list so each row has room for its icon.
struct ChargerTypePicker: View {
    @Binding var selection: ChargerType
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List(ChargerType.allCases) { type in
            Button {
                selection = type
                dismiss()
            } label: {
                HStack {
                    Label(type.displayName, systemImage: type.systemImage)
                    Spacer(minLength: 0)
                    if type == selection {
                        Image(systemName: "checkmark")
                            .foregroundStyle(.tint)
                            .accessibilityHidden(true)
                    }
                }
            }
            .accessibilityAddTraits(type == selection ? .isSelected : [])
        }
        .navigationTitle("Charger")
    }
}

/// A number set with the Digital Crown: tap to focus, turn to change.
/// VoiceOver users swipe up and down to adjust it.
struct CrownNumberField: View {
    let title: LocalizedStringKey
    let unitLabel: String
    @Binding var value: Double
    let step: Double
    let range: ClosedRange<Double>
    let fractionDigits: Int
    /// Focus this field when the screen opens, so the crown works right away.
    var focusesOnAppear = false

    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer(minLength: 4)
            Text(value, format: .number.precision(.fractionLength(fractionDigits)))
                .font(.title3.weight(.semibold))
                .monospacedDigit()
            if !unitLabel.isEmpty {
                Text(unitLabel)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(isFocused ? Color.green : .clear, lineWidth: 2)
        }
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .focusable()
        .focused($isFocused)
        // A tap alone doesn't move crown focus on watchOS; do it explicitly.
        .onTapGesture { isFocused = true }
        .task {
            guard focusesOnAppear else { return }
            try? await Task.sleep(for: .milliseconds(300))
            isFocused = true
        }
        .digitalCrownRotation(
            $value,
            from: range.lowerBound,
            through: range.upperBound,
            by: step,
            sensitivity: .low,
            isContinuous: false,
            isHapticFeedbackEnabled: true
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(Text("\(value, format: .number.precision(.fractionLength(fractionDigits))) \(unitLabel)"))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: value = min(range.upperBound, value + step)
            case .decrement: value = max(range.lowerBound, value - step)
            @unknown default: break
            }
        }
    }
}

#if DEBUG
#Preview("Quick Log") {
    let context = WatchDemoData.makeContext()
    let request = NSFetchRequest<Vehicle>(entityName: "Vehicle")
    request.predicate = NSPredicate(format: "name == %@", "Fuel Log")
    let vehicle = (try? context.fetch(request))?.first ?? Vehicle(name: "Preview")
    return NavigationStack { QuickLogView(vehicle: vehicle, mode: .fuel) }
        .environment(\.managedObjectContext, context)
}
#endif

#if DEBUG
#Preview("Quick Log – Charge") {
    let context = WatchDemoData.makeContext()
    let request = NSFetchRequest<Vehicle>(entityName: "Vehicle")
    request.predicate = NSPredicate(format: "name == %@", "Fuel Log")
    let vehicle = (try? context.fetch(request))?.first ?? Vehicle(name: "Preview")
    return NavigationStack { QuickLogView(vehicle: vehicle, mode: .charge) }
        .environment(\.managedObjectContext, context)
}
#endif
