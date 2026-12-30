//
//  ChargingSessionCoordinator.swift
//  Fuel Log
//
//  Runs an EV charging session: one shared record (App Group), a Live
//  Activity with the elapsed time and estimates, a "should be full"
//  notification, and the hand-off into the Add Charge form when it ends.
//

import SwiftUI
import CoreData
import ActivityKit
import WidgetKit
import UserNotifications
import FuelLogShared

extension ChargerType {
    /// Sensible starting power for the Start Charging sheet, in kW.
    var typicalPowerKW: Double {
        switch self {
        case .home: return 7.2
        case .publicLevel2: return 11
        case .dcFast: return 50
        }
    }
}

/// Values handed to the Add Charge form when a session ends.
struct ChargePrefill: Equatable {
    var date: Date
    var chargerType: ChargerType?
    var kWh: Double?
    var pricePerKWh: Double?
    var startSoC: Double?
    var endSoC: Double?
    var durationMinutes: Int
    var ratePlanName: String?
}

@MainActor
@Observable
final class ChargingSessionCoordinator {
    static let shared = ChargingSessionCoordinator()

    private(set) var activeSession: ChargingSession?
    /// Ended but not yet logged; survives a relaunch.
    private(set) var pendingLog: ChargingSession?

    @ObservationIgnored private var activity: Activity<ChargingSessionAttributes>?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?

    private init() {
        activeSession = ChargingSessionStore.loadActive()
        pendingLog = ChargingSessionStore.loadPending()
        // Re-attach to a Live Activity that outlived the app process.
        activity = Activity<ChargingSessionAttributes>.activities.first { $0.attributes.session.id == activeSession?.id }
        if activeSession != nil { startRefreshing() }
    }

    func isCharging(_ vehicle: Vehicle) -> Bool { activeSession?.vehicleID == vehicle.id }

    // MARK: Start / finish

    /// `donate` is false when Siri or a widget button is the caller: the system
    /// already knows about those runs, so only in-app starts are donated.
    func start(vehicle: Vehicle, chargerType: ChargerType, powerKW: Double?, startSoC: Double?, pricePerKWh: Double?, ratePlanName: String?, donate: Bool = true) {
        if activeSession != nil { finish(donate: donate) }
        if donate {
            IntentDonations.chargingStarted(vehicle: vehicle, chargerType: chargerType, powerKW: powerKW, startSoC: startSoC)
        }
        let capacity = vehicle.batteryCapacity ?? (vehicle.fuelType == .electric ? vehicle.tankCapacity : nil)
        let session = ChargingSession(vehicleID: vehicle.id, vehicleName: vehicle.name, currencyRaw: vehicle.currencyRaw, chargerTypeRaw: chargerType.rawValue, powerKW: powerKW, startSoC: startSoC, batteryCapacityKWh: capacity, pricePerKWh: pricePerKWh, ratePlanName: ratePlanName)
        ChargingSessionStore.saveActive(session)
        activeSession = session
        requestActivity(for: session)
        scheduleFullNotification(for: session)
        startRefreshing()
        WidgetCenter.shared.reloadTimelines(ofKind: FuelLogWidgetSnapshot.chargingWidgetKind)
    }

    /// Ends the running session (menu, Live Activity link or Siri) and queues
    /// it for logging. Returns the finished session, or nil if none was running.
    /// `keepActivityVisible` is for the Stop button on the Live Activity or
    /// widget: the app is not opening, so the finished activity stays on the
    /// Lock Screen as the way back in to log the charge.
    @discardableResult
    func finish(at date: Date = .now, keepActivityVisible: Bool = false, donate: Bool = true) -> ChargingSession? {
        guard var session = activeSession else { return nil }
        if donate { IntentDonations.chargingStopped() }
        session.endDate = date
        let state = contentState(for: session, finished: true)
        if let activity {
            let policy: ActivityUIDismissalPolicy = keepActivityVisible ? .default : .immediate
            Task { await activity.end(ActivityContent(state: state, staleDate: nil), dismissalPolicy: policy) }
        }
        activity = nil
        refreshTask?.cancel()
        refreshTask = nil
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.notificationID(for: session)])
        ChargingSessionStore.clearActive()
        activeSession = nil
        ChargingSessionStore.savePending(session)
        pendingLog = session
        WidgetCenter.shared.reloadTimelines(ofKind: FuelLogWidgetSnapshot.chargingWidgetKind)
        return session
    }

    // MARK: Widget bridge

    /// Lets the Stop / Start buttons on the Charging widget and Live Activity
    /// (ChargingIntents.swift, which the widget extension also compiles) reach
    /// this coordinator. Installed from Fuel_LogApp.init so it is in place even
    /// when the system launches the app in the background just to run the
    /// intent, before any scene exists.
    @MainActor
    static func installWidgetBridge() {
        ChargingIntentBridge.stop = { shared.finish(keepActivityVisible: true, donate: false) != nil }
        ChargingIntentBridge.start = { vehicleID in
            // A widget tap must not end a session that is already running
            // (another car's, or this one's when a lagging widget still shows
            // Start): start() would finish it and queue a charge nobody meant
            // to stop. Stopping stays an explicit action.
            guard shared.activeSession == nil else { return }
            let context = try FuelLogContainer.viewContext()
            guard let vehicle = try context.fetch(Vehicle.self, predicate: NSPredicate(format: "id == %@", vehicleID as CVarArg)).first,
                  vehicle.fuelType.canCharge else { return }
            shared.start(vehicle: vehicle, chargerType: .home, powerKW: ChargerType.home.typicalPowerKW, startSoC: nil, pricePerKWh: nil, ratePlanName: nil, donate: false)
        }
    }

    /// The Add Charge form has taken (or discarded) the pending session.
    func consumePending() {
        // A session stopped from the Live Activity or widget left its finished
        // activity on the Lock Screen as the way back in; it has served its
        // purpose now, so take it down rather than letting it sit for hours.
        if let pending = pendingLog {
            for stale in Activity<ChargingSessionAttributes>.activities where stale.attributes.session.id == pending.id {
                Task { await stale.end(nil, dismissalPolicy: .immediate) }
            }
        }
        ChargingSessionStore.clearPending()
        pendingLog = nil
    }

    /// What the Add Charge form should start with for an ended session.
    func prefill(for session: ChargingSession) -> ChargePrefill {
        let estimate = session.estimate()
        return ChargePrefill(date: session.startDate, chargerType: session.chargerType, kWh: estimate.kWh, pricePerKWh: session.pricePerKWh, startSoC: session.startSoC, endSoC: estimate.stateOfCharge.map { ($0 * 10).rounded() / 10 }, durationMinutes: estimate.elapsedMinutes, ratePlanName: session.ratePlanName)
    }

    // MARK: Estimates

    /// Cost so far: the fixed price when there is one, else the home rate
    /// plan's time-of-use breakdown over the session.
    func cost(for session: ChargingSession) -> Double? {
        let estimate = session.estimate()
        guard let kWh = estimate.kWh, kWh > 0 else { return nil }
        if let price = session.pricePerKWh { return kWh * price }
        guard session.chargerType == .home else { return nil }
        let plans = RatePlanStore.load()
        guard let plan = plans.first(where: { $0.name == session.ratePlanName }) ?? RatePlan.bestMatch(in: plans, on: session.startDate, vehicleID: session.vehicleID) else { return nil }
        return plan.breakdown(kWh: kWh, start: session.startDate, minutes: estimate.elapsedMinutes).cost
    }

    /// Pushes fresh estimates into the Live Activity. Runs every minute while
    /// the app is open and when it comes back to the foreground; the elapsed
    /// time itself is a live timer and needs no updates.
    func refresh() {
        guard let session = activeSession, let activity else { return }
        let state = contentState(for: session, finished: false)
        Task { await activity.update(ActivityContent(state: state, staleDate: nil)) }
    }

    private func startRefreshing() {
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                self?.refresh()
            }
        }
    }

    private func contentState(for session: ChargingSession, finished: Bool) -> ChargingSessionAttributes.ContentState {
        let estimate = session.estimate()
        return ChargingSessionAttributes.ContentState(estimatedKWh: estimate.kWh, estimatedCost: cost(for: session), estimatedSoC: estimate.stateOfCharge, isFinished: finished)
    }

    // MARK: Live Activity and notification

    private func requestActivity(for session: ChargingSession) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let content = ActivityContent(state: contentState(for: session, finished: false), staleDate: nil)
        do {
            activity = try Activity.request(attributes: ChargingSessionAttributes(session: session), content: content, pushType: nil)
        } catch {
            print("🚨 Charging Live Activity failed to start: \(error)")
        }
    }

    private static func notificationID(for session: ChargingSession) -> String { "chargingFull-\(session.id.uuidString)" }

    private func scheduleFullNotification(for session: ChargingSession) {
        guard let full = ChargingEstimate.fullDate(for: session), full.timeIntervalSinceNow > 60 else { return }
        let content = UNMutableNotificationContent()
        content.title = String(localized: "\(session.vehicleName) should be fully charged")
        content.body = String(localized: "Open Fuel Log to finish the session and log the charge.")
        content.sound = .default
        let request = UNNotificationRequest(identifier: Self.notificationID(for: session), content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: full.timeIntervalSinceNow, repeats: false))
        Task {
            let center = UNUserNotificationCenter.current()
            let settings = await center.notificationSettings()
            guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
            try? await center.add(request)
        }
    }
}

// MARK: - Start Charging sheet

struct StartChargingView: View {
    let vehicle: Vehicle
    @Environment(\.dismiss) private var dismiss
    @AppStorage(RatePlanStore.key) private var ratePlansData: Data = Data()
    @State private var chargerType: ChargerType = .home
    @State private var powerText = ChargerType.home.typicalPowerKW.formatted()
    @State private var startSoCText = ""
    @State private var priceText = ""
    @State private var usePlanRate = true

    private var plan: RatePlan? { RatePlan.bestMatch(in: RatePlanStore.load(), on: .now, vehicleID: vehicle.id) }
    private var usesPlan: Bool { chargerType == .home && plan != nil && usePlanRate }
    private var powerKW: Double? { Double(powerText.decimalNormalized).flatMap { $0 > 0 ? $0 : nil } }
    private var startSoC: Double? { Double(startSoCText.decimalNormalized).flatMap { (0...100).contains($0) ? $0 : nil } }
    private var price: Double? { Double(priceText.decimalNormalized) }
    private var capacity: Double? { vehicle.batteryCapacity ?? (vehicle.fuelType == .electric ? vehicle.tankCapacity : nil) }

    /// Preview of when the battery would be full, from the fields as typed.
    private var previewFullDate: Date? {
        let draft = ChargingSession(vehicleID: vehicle.id, vehicleName: vehicle.name, currencyRaw: vehicle.currencyRaw, chargerTypeRaw: chargerType.rawValue, powerKW: powerKW, startSoC: startSoC, batteryCapacityKWh: capacity)
        return ChargingEstimate.fullDate(for: draft)
    }

    var body: some View {
        Form {
            Section {
                Picker("Charger", selection: $chargerType) {
                    ForEach(ChargerType.allCases) { type in
                        Text(type.displayName).tag(type)
                    }
                }
                .pickerStyle(.segmented)
                HStack {
                    Text("Power")
                    Spacer()
                    TextField("Power", text: $powerText, prompt: Text(verbatim: "0"))
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 90)
                    Text("kW").foregroundStyle(.secondary)
                }
            } header: {
                Text("Charger")
            } footer: {
                Text("The power sets the energy and time-to-full estimates shown while charging. You can correct the kWh when you log the charge.")
            }

            Section {
                HStack {
                    Text("Starting Charge")
                    Spacer()
                    TextField("Starting Charge", text: $startSoCText, prompt: Text(verbatim: "0"))
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 90)
                    Text("%").foregroundStyle(.secondary)
                }
                if let full = previewFullDate {
                    LabeledContent("Full by") {
                        Text(full, style: .time)
                    }
                }
            } header: {
                Text("Battery")
            } footer: {
                if capacity == nil {
                    Text("Add the battery capacity to the vehicle to see when it will be full.")
                }
            }

            Section("Price") {
                if chargerType == .home, let plan {
                    Toggle(isOn: $usePlanRate) {
                        Text("Use \(plan.name) rates")
                    }
                }
                if !usesPlan {
                    HStack {
                        Text("Price per kWh")
                        Spacer()
                        TextField("0.00", text: $priceText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 90)
                    }
                }
            }
        }
        .formTitle(Text("Start Charging"))
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Start") {
                    ChargingSessionCoordinator.shared.start(vehicle: vehicle, chargerType: chargerType, powerKW: powerKW, startSoC: startSoC, pricePerKWh: usesPlan ? nil : price, ratePlanName: usesPlan ? plan?.name : nil)
                    dismiss()
                }
            }
        }
        .onChange(of: chargerType) { _, type in
            powerText = type.typicalPowerKW.formatted()
        }
    }
}
